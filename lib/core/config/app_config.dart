/// Development configuration. Prefer a backend key or a key saved in Profile.
class AppConfig {
  /// Optional legacy override. No shared credential is bundled with the app.
  static const String defaultGeminiApiKey = '';

  /// Optional development key from `--dart-define=GEMINI_API_KEY=...`.
  static const String envGeminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  /// Get the active built-in API key
  static String get builtInKey {
    if (envGeminiApiKey.trim().isNotEmpty) {
      return envGeminiApiKey.trim();
    }
    if (defaultGeminiApiKey.trim().isNotEmpty) {
      return defaultGeminiApiKey.trim();
    }
    return '';
  }
}
