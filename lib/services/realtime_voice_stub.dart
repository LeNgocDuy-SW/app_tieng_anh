import 'realtime_voice_contract.dart';

RealtimeVoiceClient createRealtimeVoiceClient() => _UnsupportedVoiceClient();

class _UnsupportedVoiceClient implements RealtimeVoiceClient {
  @override
  bool get supported => false;

  @override
  Future<void> start(
    Map<String, dynamic> options,
    RealtimeVoiceEvent onEvent,
  ) => Future.error(
    UnsupportedError('Live voice requires a supported browser.'),
  );

  @override
  void setMuted(bool muted) {}

  @override
  void stop() {}
}
