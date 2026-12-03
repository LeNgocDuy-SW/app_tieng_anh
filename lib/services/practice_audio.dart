import 'dart:async';
import 'package:flutter_tts/flutter_tts.dart';

/// Per-screen device voice. Never falls back to a paid AI request.
class PracticeAudio {
  final FlutterTts _tts = FlutterTts();
  bool _disposed = false;
  int _generation = 0;
  Completer<void>? _playing;

  PracticeAudio() {
    _tts.setCompletionHandler(() {
      if (!(_playing?.isCompleted ?? true)) {
        _playing!.complete();
      }
    });
    _tts.setCancelHandler(() {
      if (!(_playing?.isCompleted ?? true)) {
        _playing!.completeError(StateError('Đã dừng phát.'));
      }
    });
    _tts.setErrorHandler((message) {
      if (!(_playing?.isCompleted ?? true)) {
        _playing!.completeError(StateError('$message'));
      }
    });
  }

  Future<void> speak(String text, {bool slow = false}) async {
    if (_disposed) {
      throw StateError('Voice closed');
    }
    await stop();
    final generation = _generation;
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(slow ? .30 : .45);
    await _tts.setVolume(1);
    await _tts.awaitSpeakCompletion(true);
    if (_disposed || generation != _generation) {
      return;
    }
    final completion = Completer<void>();
    _playing = completion;
    try {
      // Both platform errors and completion events settle this operation. Web
      // speech errors do not always settle the plugin's own speak Future.
      final platform = _tts.speak(text).then<void>((result) {
        if (result == 0) {
          throw StateError('Không có giọng đọc tiếng Anh trên thiết bị.');
        }
      });
      await Future.any<void>([
        platform,
        completion.future,
      ]).timeout(const Duration(seconds: 35));
    } catch (_) {
      await stop().catchError((Object _) {});
      rethrow;
    } finally {
      if (!completion.isCompleted) {
        completion.complete();
      }
      if (identical(_playing, completion)) {
        _playing = null;
      }
    }
  }

  Future<void> stop() async {
    _generation++;
    final playing = _playing;
    _playing = null;
    if (playing != null && !playing.isCompleted) {
      playing.complete();
    }
    await _tts.stop();
  }

  void dispose() {
    _disposed = true;
    unawaited(stop().catchError((Object _) {}));
  }
}
