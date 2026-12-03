import 'realtime_voice_contract.dart';
import 'realtime_voice_stub.dart'
    if (dart.library.js_interop) 'realtime_voice_web.dart'
    as platform;

export 'realtime_voice_contract.dart';

RealtimeVoiceClient createRealtimeVoiceClient() =>
    platform.createRealtimeVoiceClient();
