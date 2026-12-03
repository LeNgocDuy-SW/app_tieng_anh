typedef RealtimeVoiceEvent = void Function(Map<String, dynamic> event);

/// A live voice connection. Implementations must release the microphone in stop.
abstract interface class RealtimeVoiceClient {
  bool get supported;
  Future<void> start(Map<String, dynamic> options, RealtimeVoiceEvent onEvent);
  void setMuted(bool muted);
  void stop();
}
