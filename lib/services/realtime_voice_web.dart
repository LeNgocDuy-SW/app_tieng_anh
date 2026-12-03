import 'dart:convert';
import 'dart:js_interop';

import 'realtime_voice_contract.dart';

@JS('capyRealtime')
external _BrowserVoiceClient? get _browserClient;

extension type _BrowserVoiceClient(JSObject _) implements JSObject {
  external bool get supported;
  external JSPromise<JSAny?> start(JSAny? options, JSFunction callback);
  external void setMuted(bool muted);
  external void stop();
}

RealtimeVoiceClient createRealtimeVoiceClient() => _WebVoiceClient();

class _WebVoiceClient implements RealtimeVoiceClient {
  @override
  bool get supported => _browserClient?.supported ?? false;

  @override
  Future<void> start(
    Map<String, dynamic> options,
    RealtimeVoiceEvent onEvent,
  ) async {
    final client = _browserClient;
    if (client == null || !client.supported) {
      throw UnsupportedError('Live voice is unavailable in this browser.');
    }
    await client
        .start(
          options.jsify(),
          ((JSString raw) {
            final decoded = jsonDecode(raw.toDart);
            if (decoded is Map<String, dynamic>) onEvent(decoded);
          }).toJS,
        )
        .toDart;
  }

  @override
  void setMuted(bool muted) => _browserClient?.setMuted(muted);

  @override
  void stop() => _browserClient?.stop();
}
