import 'package:capylingo/core/config/app_config.dart';
import 'package:capylingo/services/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('No rejected shared API credential is bundled with the application', () {
    expect(AppConfig.defaultGeminiApiKey, isEmpty);
    expect(AppConfig.builtInKey, AppConfig.envGeminiApiKey.trim());
  });

  test(
    'A configured profile key is used instead of development defaults',
    () async {
      await GeminiService.setApiKey(' profile-test-key ');
      expect(await GeminiService.getApiKey(), 'profile-test-key');
      await GeminiService.setApiKey('');
      expect(
        await GeminiService.getApiKey(),
        AppConfig.builtInKey.isEmpty ? isNull : AppConfig.builtInKey,
      );
    },
  );
}
