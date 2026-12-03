import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:http/http.dart' as http;
import 'dictionary_service.dart';

class AudioService {
  static final AudioService _instance = AudioService._internal();
  factory AudioService() => _instance;
  AudioService._internal();

  FlutterTts? _flutterTts;
  AudioPlayer? _sfxPlayer;
  AudioPlayer? _wordVoicePlayer;
  bool _isTtsInitialized = false;

  // In-memory cache of downloaded MP3 voice bytes for zero-latency replay
  static final Map<String, Uint8List> _voiceBytesCache = {};

  // Cached synthesized PCM WAV sound effects
  static Uint8List? _tapWav;
  static Uint8List? _successWav;
  static Uint8List? _celebrationWav;
  static Uint8List? _errorWav;

  Future<void> _initTts() async {
    if (_isTtsInitialized) return;
    try {
      final tts = FlutterTts();
      _flutterTts = tts;
      await tts.setVolume(1.0);
      await tts.setPitch(1.0);
      await tts.setSpeechRate(0.48);
      await tts.awaitSpeakCompletion(false);

      // Check whether the device has an installed English TTS engine (missing on some China/OEM ROMs)
      bool foundEnglish = false;
      const candidates = ['en-US', 'en-GB', 'en'];
      for (final lang in candidates) {
        try {
          final isAvail = await tts.isLanguageAvailable(lang);
          if (isAvail == true || isAvail == 1) {
            await tts.setLanguage(lang);
            foundEnglish = true;
            break;
          }
        } catch (_) {}
      }
      if (!foundEnglish) {
        try {
          await tts.setLanguage('en-US');
        } catch (_) {}
      }

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await tts.setSharedInstance(true);
        await tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          ],
          IosTextToSpeechAudioMode.defaultMode,
        );
      }

      _isTtsInitialized = true;
    } catch (e) {
      debugPrint('AudioService TTS init skipped: $e');
    }
  }

  Future<Uint8List?> _downloadAudioBytes(
    String url, {
    required String cacheKey,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final existing = _voiceBytesCache[cacheKey];
    if (existing != null) return existing;

    try {
      final res = await http
          .get(
            Uri.parse(url),
            headers: const {'User-Agent': 'Mozilla/5.0 (Linux; Android 14)'},
          )
          .timeout(timeout);
      if (res.statusCode == 200 && res.bodyBytes.length > 400) {
        final ct = (res.headers['content-type'] ?? '').toLowerCase();
        if (!ct.contains('text/html')) {
          _voiceBytesCache[cacheKey] = res.bodyBytes;
          return res.bodyBytes;
        }
      }
    } catch (e) {
      debugPrint('Audio download skipped for $cacheKey: $e');
    }
    return null;
  }

  Future<bool> _playAudioBytes(Uint8List bytes, {double playbackRate = 1.0}) async {
    try {
      await _flutterTts?.stop();
      _wordVoicePlayer ??= AudioPlayer();
      await _wordVoicePlayer!.stop();
      await _wordVoicePlayer!.setVolume(1.0);
      if (playbackRate != 1.0) {
        try {
          await _wordVoicePlayer!.setPlaybackRate(playbackRate);
        } catch (_) {}
      }
      await _wordVoicePlayer!.play(BytesSource(bytes));
      return true;
    } catch (e) {
      debugPrint('AudioPlayer play BytesSource failed: $e');
      return false;
    }
  }

  Future<bool> _speakViaOnlineTts(String text, {bool isSlow = false, String language = 'en'}) async {
    if (text.length > 200) return false;
    final key = 'gtts_${language}_${text.toLowerCase()}';
    final url =
        'https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=$language&q=${Uri.encodeComponent(text)}';
    final bytes = await _downloadAudioBytes(url, cacheKey: key);
    if (bytes == null) return false;
    return _playAudioBytes(bytes, playbackRate: isSlow ? 0.72 : 1.0);
  }

  Future<void> _speakViaDeviceTts(String text, {bool isSlow = false, String language = 'en'}) async {
    try {
      await _initTts();
      final tts = _flutterTts;
      if (tts != null) {
        await tts.stop();
        await tts.setLanguage(language == 'vi' ? 'vi-VN' : 'en-US');
        await tts.setVolume(1.0);
        await tts.setSpeechRate(isSlow ? 0.28 : 0.48);
        await tts.speak(text);
      }
    } catch (e) {
      debugPrint('TTS speak skipped: $e');
    }
  }

  /// Speak English word or sentence out loud.
  /// Prefers neural MP3 voice bytes (works even on phones missing Google TTS like OPPO/China ROMs),
  /// with seamless automatic fallback to on-device FlutterTts when offline.
  Future<void> speak(String text, {bool isSlow = false, String language = 'en'}) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;

    await _wordVoicePlayer?.stop();

    // 1. Try crisp neural online MP3 bytes (works on every Android/iOS/Windows device)
    final onlinePlayed = await _speakViaOnlineTts(cleanText, isSlow: isSlow, language: language);
    if (onlinePlayed) return;

    // 2. Offline / long-text fallback: on-device TTS engine
    await _speakViaDeviceTts(cleanText, isSlow: isSlow, language: language);
  }

  /// Speak an English vocabulary word preferring authentic MP3 from Dictionary API,
  /// then Google TTS neural MP3, and finally on-device TTS.
  Future<void> speakWord(String word) async {
    final cleanWord = word.trim();
    if (cleanWord.isEmpty) return;

    try {
      final entry = DictionaryService.getCached(cleanWord) ??
          await DictionaryService.lookupWord(
            cleanWord,
            timeout: const Duration(milliseconds: 2200),
          );
      final audioUrl = entry?.audioUrl;
      if (audioUrl != null && audioUrl.isNotEmpty) {
        final mp3Bytes = await _downloadAudioBytes(
          audioUrl,
          cacheKey: 'dict_${cleanWord.toLowerCase()}',
        );
        if (mp3Bytes != null && await _playAudioBytes(mp3Bytes)) {
          return;
        }
      }
    } catch (e) {
      debugPrint('Dictionary MP3 fallback for "$cleanWord": $e');
    }

    await speak(cleanWord);
  }

  /// Stop ongoing speech
  Future<void> stop() async {
    try {
      await _flutterTts?.stop();
      await _wordVoicePlayer?.stop();
    } catch (_) {}
  }

  /// Subtle crisp pop when tapping interactive chips or cards
  Future<void> playTapPop() async {
    _tapWav ??= _synthesizeNotes([
      _ToneNote(freq: 660, durationMs: 45, volume: 0.25),
    ]);
    await _playWavBytes(_tapWav!);
  }

  /// Cheerful rising chime when completing an exercise, saving word, or saying phrase right
  Future<void> playSuccessChime() async {
    _successWav ??= _synthesizeNotes([
      _ToneNote(freq: 523.25, durationMs: 95, volume: 0.35), // C5
      _ToneNote(freq: 659.25, durationMs: 110, volume: 0.40), // E5
      _ToneNote(freq: 783.99, durationMs: 190, volume: 0.42), // G5
    ]);
    await _playWavBytes(_successWav!);
  }

  /// Uplifting celebratory fanfare when finishing an entire lesson or checkpoint
  Future<void> playCelebrationFanfare() async {
    _celebrationWav ??= _synthesizeNotes([
      _ToneNote(freq: 523.25, durationMs: 100, volume: 0.35), // C5
      _ToneNote(freq: 659.25, durationMs: 100, volume: 0.38), // E5
      _ToneNote(freq: 783.99, durationMs: 110, volume: 0.40), // G5
      _ToneNote(freq: 1046.50, durationMs: 280, volume: 0.45), // C6
    ]);
    await _playWavBytes(_celebrationWav!);
  }

  /// Soft low tone for incorrect answers
  Future<void> playErrorTone() async {
    _errorWav ??= _synthesizeNotes([
      _ToneNote(freq: 293.66, durationMs: 110, volume: 0.32), // D4
      _ToneNote(freq: 220.00, durationMs: 180, volume: 0.32), // A3
    ]);
    await _playWavBytes(_errorWav!);
  }

  Future<void> _playWavBytes(Uint8List bytes) async {
    try {
      _sfxPlayer ??= AudioPlayer();
      await _sfxPlayer!.stop();
      await _sfxPlayer!.setVolume(1.0);
      await _sfxPlayer!.play(BytesSource(bytes));
    } catch (e) {
      debugPrint('SFX play skipped: $e');
    }
  }

  /// Synthesize a crisp 16-bit mono PCM WAV buffer in memory from a sequence of musical notes
  static Uint8List _synthesizeNotes(List<_ToneNote> notes) {
    const int sampleRate = 22050;
    final List<int> pcmSamples = [];

    for (final note in notes) {
      final int numSamples = (sampleRate * note.durationMs / 1000).round();
      final int attackSamples = math.min(180, numSamples ~/ 4);
      for (int i = 0; i < numSamples; i++) {
        final double t = i / sampleRate;
        // Envelope: crisp fade-in + warm exponential fade-out
        double env = 1.0;
        if (i < attackSamples) {
          env = i / attackSamples;
        } else {
          final double progress = (i - attackSamples) / (numSamples - attackSamples);
          env = math.pow(1.0 - progress, 1.5).toDouble();
        }
        // Warm bell timbre (fundamental + soft octave overtone)
        final double wave = 0.78 * math.sin(2 * math.pi * note.freq * t) +
            0.22 * math.sin(2 * math.pi * (note.freq * 2) * t);
        final int sample = (wave * env * note.volume * 32767).round().clamp(-32767, 32767);
        pcmSamples.add(sample);
      }
    }

    final int dataSize = pcmSamples.length * 2;
    final ByteData header = ByteData(44 + dataSize);

    // RIFF header
    header.setUint8(0, 0x52); // R
    header.setUint8(1, 0x49); // I
    header.setUint8(2, 0x46); // F
    header.setUint8(3, 0x46); // F
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint8(8, 0x57); // W
    header.setUint8(9, 0x41); // A
    header.setUint8(10, 0x56); // V
    header.setUint8(11, 0x45); // E

    // fmt chunk
    header.setUint8(12, 0x66); // f
    header.setUint8(13, 0x6D); // m
    header.setUint8(14, 0x74); // t
    header.setUint8(15, 0x20); // space
    header.setUint32(16, 16, Endian.little); // PCM subchunk size
    header.setUint16(20, 1, Endian.little); // Linear PCM
    header.setUint16(22, 1, Endian.little); // Mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    header.setUint16(32, 2, Endian.little); // block align
    header.setUint16(34, 16, Endian.little); // bits per sample

    // data chunk
    header.setUint8(36, 0x64); // d
    header.setUint8(37, 0x61); // a
    header.setUint8(38, 0x74); // t
    header.setUint8(39, 0x61); // a
    header.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < pcmSamples.length; i++) {
      header.setInt16(44 + i * 2, pcmSamples[i], Endian.little);
    }

    return header.buffer.asUint8List();
  }
}

class _ToneNote {
  final double freq;
  final int durationMs;
  final double volume;
  const _ToneNote({required this.freq, required this.durationMs, this.volume = 0.35});
}
