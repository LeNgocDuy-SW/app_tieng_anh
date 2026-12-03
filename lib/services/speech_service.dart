import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../models/pronunciation_result.dart';
import 'gemini_service.dart';

class SpeechService {
  static final SpeechService _instance = SpeechService._internal();
  factory SpeechService() => _instance;
  SpeechService._internal();

  final stt.SpeechToText _speech = stt.SpeechToText();
  AudioRecorder? _recorder;

  bool _isInitialized = false;
  bool _osSttAvailable = false;
  bool _isUsingRecorder = false;
  bool _isFinalizingRecorder = false;
  bool _hasReceivedWordsInSession = false;
  String _preferredLocalePrefix = 'en';
  List<stt.LocaleName> _locales = [];

  final BytesBuilder _pcmBuffer = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _pcmSubscription;
  Timer? _vadTimer;
  double _maxRmsInSession = 0.0;
  double _noiseFloorRms = 0.008;
  final List<double> _noiseSamples = [];
  DateTime? _recordStartTime;
  DateTime? _lastSpeechDetectedAt;
  bool _heardSpeechInRecorder = false;
  Duration _silenceStopDelay = const Duration(milliseconds: 950);
  Duration _maxCaptureDuration = const Duration(seconds: 10);

  /// Live normalized microphone volume (0.0 -> 1.0) so UI can visualize voice activity
  final ValueNotifier<double> micLevel = ValueNotifier<double>(0.0);

  // Mutable callbacks so screen switches never invoke stale closures
  void Function(String recognizedWords, bool isFinal)? _onResultCb;
  void Function(String status)? _onStatusCb;
  void Function(String error)? _onErrorCb;

  bool get isListening => _speech.isListening || _isUsingRecorder;
  bool get isUsingRecorder => _isUsingRecorder;

  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    _onStatusCb = onStatus ?? _onStatusCb;
    _onErrorCb = onError ?? _onErrorCb;

    try {
      if (!_isInitialized) {
        _osSttAvailable = await _speech.initialize(
          onStatus: (status) => _onStatusCb?.call(status),
          onError: (err) => _handleOsSpeechError(err.errorMsg),
        );
        _isInitialized = true;
        if (_osSttAvailable) {
          try {
            _locales = await _speech
                .locales()
                .timeout(const Duration(milliseconds: 500), onTimeout: () => []);
          } catch (_) {
            _locales = [];
          }
          // If the device returned 0 locales (e.g. OPPO China ROM with third-party stub
          // like ClaudeRecognitionService rather than Google Speech Services), bypass OS STT.
          if (_locales.isEmpty && defaultTargetPlatform == TargetPlatform.android) {
            _osSttAvailable = false;
          }
        }
      }
      return _osSttAvailable;
    } catch (e) {
      debugPrint('SpeechService initialize error: $e');
      _osSttAvailable = false;
      return false;
    }
  }

  Future<void> _handleOsSpeechError(String errorMsg) async {
    final lower = errorMsg.toLowerCase();
    final isRecognizerFailure = lower.contains('client') ||
        lower.contains('not_available') ||
        lower.contains('recognizer') ||
        lower.contains('service') ||
        lower.contains('network') ||
        lower.contains('busy');

    if (!_hasReceivedWordsInSession && !_isUsingRecorder && isRecognizerFailure) {
      _osSttAvailable = false;
      try {
        await _speech.cancel();
      } catch (_) {}
      final ok = await _startRecorderCapture();
      if (ok) return;
    }
    _onErrorCb?.call(errorMsg);
  }

  /// Start capturing user's real voice from microphone.
  /// Uses OS SpeechRecognizer when genuinely supported, and automatically uses
  /// direct hardware AudioRecorder + Gemini transcription on devices without Google STT.
  Future<bool> startListening({
    required void Function(String recognizedWords, bool isFinal) onResult,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
    String preferredLocalePrefix = 'en',
    Duration listenFor = const Duration(seconds: 12),
    Duration pauseFor = const Duration(seconds: 3),
  }) async {
    _onResultCb = onResult;
    _onStatusCb = onStatus;
    _onErrorCb = onError;
    _preferredLocalePrefix = preferredLocalePrefix;
    _hasReceivedWordsInSession = false;
    _maxCaptureDuration = listenFor;
    _silenceStopDelay = Duration(
      milliseconds: pauseFor.inMilliseconds.clamp(700, 1400),
    );

    try {
      await cancelListening();
    } catch (_) {}

    try {
      final osReady = await initialize(onStatus: onStatus, onError: onError);
      if (osReady && _osSttAvailable && _locales.isNotEmpty) {
        String? localeId;
        for (final loc in _locales) {
          if (loc.localeId.toLowerCase().startsWith(preferredLocalePrefix.toLowerCase())) {
            localeId = loc.localeId;
            break;
          }
        }
        localeId ??= preferredLocalePrefix.toLowerCase().startsWith('vi') ? 'vi-VN' : 'en-US';

        await _speech.listen(
          onResult: (res) {
            if (res.recognizedWords.trim().isNotEmpty) {
              _hasReceivedWordsInSession = true;
            }
            _onResultCb?.call(res.recognizedWords, res.finalResult);
          },
          listenOptions: stt.SpeechListenOptions(
            partialResults: true,
            cancelOnError: true,
            listenMode: stt.ListenMode.dictation,
            listenFor: listenFor,
            pauseFor: pauseFor,
            localeId: localeId,
          ),
        );
        return true;
      }
    } catch (e) {
      debugPrint('OS SpeechRecognizer skipped, using direct AudioRecorder: $e');
      _osSttAvailable = false;
    }

    return _startRecorderCapture();
  }

  Future<bool> _startRecorderCapture() async {
    try {
      _recorder ??= AudioRecorder();
      final permitted = await _recorder!.hasPermission();
      if (!permitted) {
        return false;
      }

      _pcmBuffer.clear();
      await _pcmSubscription?.cancel();
      _pcmSubscription = null;
      _vadTimer?.cancel();
      _vadTimer = null;

      _maxRmsInSession = 0.0;
      _noiseFloorRms = 0.008;
      _noiseSamples.clear();
      _heardSpeechInRecorder = false;
      _recordStartTime = DateTime.now();
      _lastSpeechDetectedAt = null;
      _isFinalizingRecorder = false;

      final stream = await _recorder!.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );

      _isUsingRecorder = true;
      _onStatusCb?.call('listening');

      // Periodic VAD timer guarantees auto-stop once user stops talking (no Stop tap needed)
      _vadTimer = Timer.periodic(const Duration(milliseconds: 150), (_) {
        if (!_isUsingRecorder || _isFinalizingRecorder) return;
        final now = DateTime.now();
        final start = _recordStartTime;
        if (start == null) return;
        final totalMs = now.difference(start).inMilliseconds;

        if (_heardSpeechInRecorder && _lastSpeechDetectedAt != null) {
          final silentMs = now.difference(_lastSpeechDetectedAt!).inMilliseconds;
          if (silentMs >= _silenceStopDelay.inMilliseconds && totalMs >= 650) {
            stopListening();
            return;
          }
        } else if (!_heardSpeechInRecorder && totalMs >= 4500) {
          // User pressed mic and didn't say anything within 4.5s -> auto-finish cleanly
          stopListening();
          return;
        }

        if (totalMs >= _maxCaptureDuration.inMilliseconds) {
          stopListening();
        }
      });

      _pcmSubscription = stream.listen(
        (chunk) {
          _pcmBuffer.add(chunk);
          final rms = _computePcm16Rms(chunk);
          if (rms > _maxRmsInSession) _maxRmsInSession = rms;
          micLevel.value = (rms * 6.0).clamp(0.0, 1.0);

          final now = DateTime.now();
          if (!_heardSpeechInRecorder && _noiseSamples.length < 6) {
            _noiseSamples.add(rms);
            final avgNoise = _noiseSamples.reduce((a, b) => a + b) / _noiseSamples.length;
            _noiseFloorRms = avgNoise.clamp(0.003, 0.03);
          }

          final speechThreshold = math.max(0.016, math.min(0.065, _noiseFloorRms * 2.2));
          if (rms > speechThreshold) {
            _heardSpeechInRecorder = true;
            _lastSpeechDetectedAt = now;
          } else if (_heardSpeechInRecorder &&
              _lastSpeechDetectedAt != null &&
              _recordStartTime != null &&
              now.difference(_lastSpeechDetectedAt!).inMilliseconds >=
                  _silenceStopDelay.inMilliseconds &&
              now.difference(_recordStartTime!).inMilliseconds >= 650 &&
              !_isFinalizingRecorder) {
            // Auto-stop smoothly after user pauses speaking!
            stopListening();
          }
        },
        onError: (err) {
          debugPrint('PCM stream error: $err');
        },
      );
      return true;
    } catch (e) {
      debugPrint('AudioRecorder startStream failed: $e');
      _isUsingRecorder = false;
      micLevel.value = 0.0;
      return false;
    }
  }

  static double _computePcm16Rms(Uint8List bytes) {
    if (bytes.length < 2) return 0.0;
    final sampleCount = bytes.length ~/ 2;
    double sumSquares = 0.0;
    for (int i = 0; i < sampleCount * 2; i += 2) {
      int sample = bytes[i] | (bytes[i + 1] << 8);
      if (sample >= 0x8000) sample -= 0x10000;
      final norm = sample / 32768.0;
      sumSquares += norm * norm;
    }
    return math.sqrt(sumSquares / sampleCount);
  }

  Future<void> stopListening() async {
    if (_isUsingRecorder) {
      if (_isFinalizingRecorder) return;
      _isFinalizingRecorder = true;
      _isUsingRecorder = false;
      micLevel.value = 0.0;
      _vadTimer?.cancel();
      _vadTimer = null;

      try {
        await _pcmSubscription?.cancel();
        _pcmSubscription = null;
        await _recorder?.stop();
      } catch (_) {}

      final pcmBytes = _pcmBuffer.takeBytes();
      _isFinalizingRecorder = false;

      if (pcmBytes.length < 3200 || _maxRmsInSession < 0.003) {
        _onResultCb?.call('', true);
        _onStatusCb?.call('done');
        return;
      }

      final wavBytes = buildWavBytes(pcmBytes, sampleRate: 16000, channels: 1);
      final outcome = await GeminiService.transcribeAudioBytes(
        wavBytes,
        mimeType: 'audio/wav',
        languageHint: _preferredLocalePrefix,
      );

      if (!outcome.isSuccess) {
        _onErrorCb?.call(outcome.errorMessage ?? 'ai_transcription_failed');
        _onStatusCb?.call('done');
        return;
      }

      _onResultCb?.call(outcome.text ?? '', true);
      _onStatusCb?.call('done');
      return;
    }

    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  Future<void> cancelListening() async {
    micLevel.value = 0.0;
    _vadTimer?.cancel();
    _vadTimer = null;
    if (_isUsingRecorder) {
      _isUsingRecorder = false;
      _isFinalizingRecorder = false;
      try {
        await _pcmSubscription?.cancel();
        _pcmSubscription = null;
        _pcmBuffer.clear();
        await _recorder?.cancel();
      } catch (_) {}
      return;
    }

    try {
      if (_speech.isListening) {
        await _speech.cancel();
      }
    } catch (_) {}
  }

  /// Wrap raw 16-bit mono/stereo PCM samples with a standard 44-byte RIFF/WAVE header.
  static Uint8List buildWavBytes(
    Uint8List pcmBytes, {
    int sampleRate = 16000,
    int channels = 1,
    int bitsPerSample = 16,
  }) {
    final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
    final blockAlign = channels * (bitsPerSample ~/ 8);
    final dataSize = pcmBytes.length;
    final header = ByteData(44);

    header.setUint8(0, 0x52);
    header.setUint8(1, 0x49);
    header.setUint8(2, 0x46);
    header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint8(8, 0x57);
    header.setUint8(9, 0x41);
    header.setUint8(10, 0x56);
    header.setUint8(11, 0x45);
    header.setUint8(12, 0x66);
    header.setUint8(13, 0x6D);
    header.setUint8(14, 0x74);
    header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    header.setUint8(36, 0x64);
    header.setUint8(37, 0x61);
    header.setUint8(38, 0x74);
    header.setUint8(39, 0x61);
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setAll(0, header.buffer.asUint8List());
    out.setAll(44, pcmBytes);
    return out;
  }

  /// Compare spoken words against target sentence and compute real per-word accuracy
  static PronunciationResult evaluateSpokenSentence({
    required String targetSentence,
    required String spokenText,
    String? defaultTip,
  }) {
    final targetWordsRaw = targetSentence.trim().split(RegExp(r'\s+'));
    final normalizedSpokenWords =
        _normalize(spokenText).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

    if (normalizedSpokenWords.isEmpty) {
      final emptyScored = targetWordsRaw.map((w) {
        return WordScore(
          word: w,
          score: 0,
          status: 'red',
          ipa: '/${_normalize(w)}/',
          tip: 'Chưa ghi nhận được từ "$w". Hãy nói to và rõ hơn gần micro.',
        );
      }).toList();
      return PronunciationResult(
        targetSentence: targetSentence,
        overallScore: 0,
        cadenceWpm: 0,
        mainTip: 'Chưa nhận được giọng nói. Vui lòng nói rõ vào micro và thử lại nhé!',
        words: emptyScored,
      );
    }

    final scoredWords = <WordScore>[];
    int totalScore = 0;
    String? weakestWord;
    int lowestWordScore = 101;

    for (final rawTarget in targetWordsRaw) {
      final cleanTarget = _normalize(rawTarget);
      if (cleanTarget.isEmpty) continue;

      int bestWordScore = 35;
      String status = 'red';
      String? tip;

      if (normalizedSpokenWords.contains(cleanTarget)) {
        bestWordScore = 100;
        status = 'green';
      } else {
        final sim = evaluateWordAccuracy(rawTarget, spokenText);
        if (sim >= 85) {
          bestWordScore = sim;
          status = 'green';
        } else if (sim >= 75) {
          bestWordScore = sim;
          status = 'yellow';
          tip = 'Từ "$rawTarget" phát âm gần đúng ($sim%), đạt yêu cầu!';
        } else if (sim >= 55) {
          bestWordScore = sim;
          status = 'yellow';
          tip = 'Cần đọc rõ âm cuối và trọng âm của từ "$rawTarget".';
        } else {
          bestWordScore = math.max(25, sim);
          status = 'red';
          tip = 'Chưa nghe rõ từ "$rawTarget". Hãy bấm "Nghe mẫu" và đọc lại theo nhịp chậm.';
        }
      }

      if (bestWordScore < lowestWordScore) {
        lowestWordScore = bestWordScore;
        weakestWord = rawTarget;
      }

      totalScore += bestWordScore;
      scoredWords.add(WordScore(
        word: rawTarget,
        score: bestWordScore,
        status: status,
        ipa: '/$cleanTarget/',
        tip: tip,
      ));
    }

    final avg = scoredWords.isNotEmpty ? (totalScore / scoredWords.length).round() : 0;
    final tipText = avg >= 85
        ? 'Tuyệt vời! Bạn phát âm rất chuẩn xác và rõ ràng!'
        : (weakestWord != null
            ? (defaultTip ?? 'Tập trung đọc rõ từ "$weakestWord" để nâng điểm cao hơn nhé!')
            : (defaultTip ?? 'Hãy nói to, rõ từng âm tiết và giữ nhịp tự nhiên.'));

    return PronunciationResult(
      targetSentence: targetSentence,
      overallScore: avg,
      cadenceWpm: 90 + (normalizedSpokenWords.length * 4).clamp(0, 40),
      mainTip: tipText,
      words: scoredWords,
    );
  }

  /// Score how accurately [spokenText] matches [targetWord] on a 0..100 scale.
  /// Allows natural phonetic / minor STT variations so >= 75% counts as passing.
  static int evaluateWordAccuracy(String targetWord, String spokenText) {
    final normTarget = _normalize(targetWord);
    final normSpoken = _normalize(spokenText);
    if (normTarget.isEmpty || normSpoken.isEmpty) return 0;

    final spokenWords = normSpoken.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (spokenWords.isEmpty) return 0;

    final targetWords = normTarget.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final compactTarget = targetWords.join('');
    final compactSpoken = spokenWords.join('');

    if (normSpoken.contains(normTarget) || compactSpoken.contains(compactTarget)) {
      return 100;
    }

    // Check single words AND contiguous phrase windows matching target word count
    final candidates = <String>{...spokenWords};
    final winSize = targetWords.length.clamp(1, 4);
    for (int i = 0; i + winSize <= spokenWords.length; i++) {
      candidates.add(spokenWords.sublist(i, i + winSize).join(' '));
      candidates.add(spokenWords.sublist(i, i + winSize).join(''));
    }

    int bestScore = 0;
    final targetPh = _phoneticSkeleton(compactTarget);

    for (final cand in candidates) {
      if (cand == normTarget || cand == compactTarget) return 100;

      final candCompact = cand.replaceAll(' ', '');
      final candPh = _phoneticSkeleton(candCompact);
      if (targetPh.isNotEmpty && candPh == targetPh) {
        if (90 > bestScore) bestScore = 90;
      }

      final maxLen = math.max(compactTarget.length, candCompact.length);
      if (maxLen == 0) continue;
      final rawDist = _levenshtein(compactTarget, candCompact);
      int score = ((1.0 - (rawDist / maxLen)) * 100).round();

      // Compare phonetic skeletons too so c/k, ee/i, ph/f STT variations are scored fairly
      if (targetPh.isNotEmpty && candPh.isNotEmpty) {
        final phMax = math.max(targetPh.length, candPh.length);
        final phDist = _levenshtein(targetPh, candPh);
        final phScore = ((1.0 - (phDist / phMax)) * 92).round();
        if (phScore > score) score = phScore;
      }

      // Generous bonus when phonetic first letter matches and length is very close
      if (((targetPh.isNotEmpty && candPh.isNotEmpty && targetPh[0] == candPh[0]) ||
              compactTarget[0] == candCompact[0]) &&
          (compactTarget.length - candCompact.length).abs() <= 1 &&
          rawDist <= 2) {
        score = math.min(96, score + 9);
      }

      if (score > bestScore) bestScore = score;
    }

    return bestScore.clamp(0, 100);
  }

  static String _phoneticSkeleton(String word) {
    var s = word.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (s.isEmpty) return s;
    s = s
        .replaceAll('ph', 'f')
        .replaceAll('ck', 'k')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('z', 's')
        .replaceAll('ee', 'i')
        .replaceAll('ea', 'i')
        .replaceAll('oo', 'u')
        .replaceAll(RegExp(r'(.)\1+'), r'$1');
    return s;
  }

  /// Check if target flashcard word matches spoken speech (>= 75% accuracy passes without retry)
  static bool isWordSpokenMatch(String targetWord, String spokenText) {
    return evaluateWordAccuracy(targetWord, spokenText) >= 75;
  }

  static String _normalize(String input) {
    return input.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), '').trim();
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);

    for (int i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      for (int j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }
}
