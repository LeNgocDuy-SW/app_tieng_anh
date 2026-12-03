import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/survey_result.dart';
import '../models/curriculum_model.dart';
import '../models/vocab_word.dart';
import '../core/config/app_config.dart';
import 'dictionary_service.dart';

class GeminiGenerationResult {
  final CurriculumModel? curriculum;
  final String? errorMessage;
  final bool isSuccess;

  GeminiGenerationResult.success(this.curriculum)
    : errorMessage = null,
      isSuccess = true;

  GeminiGenerationResult.failure(this.errorMessage)
    : curriculum = null,
      isSuccess = false;
}

class AudioTranscriptionResult {
  final String? text;
  final String? errorMessage;

  const AudioTranscriptionResult({this.text, this.errorMessage});

  bool get isSuccess => text != null;
}

/// A safe, actionable error that can be displayed without exposing credentials.
class GeminiServiceException implements Exception {
  final String message;
  final String code;

  const GeminiServiceException(this.message, {required this.code});

  @override
  String toString() => message;
}

class GeminiService {
  static const String keyGeminiApiKey = 'gemini_api_key';
  static const String _interactiveModel = String.fromEnvironment(
    'GEMINI_MODEL',
    defaultValue: 'gemini-3.5-flash-lite',
  );

  static const List<String> _textModels = [
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-flash-lite-latest',
    'gemini-3.8-flash',
    'gemini-flash-latest',
  ];

  static const List<String> _audioModels = [
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-flash-lite-latest',
    'gemini-3.8-flash',
    'gemini-3.5-transcribe',
  ];

  static String _extractText(Map<String, dynamic> bodyJson) {
    final candidates = bodyJson['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return '';
    final content = candidates[0]['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    if (parts == null || parts.isEmpty) return '';
    final buffer = StringBuffer();
    for (final p in parts) {
      if (p is Map && p['thought'] == true) continue;
      final t = (p is Map ? p['text'] : null) as String?;
      if (t != null && t.isNotEmpty) {
        buffer.write(t);
      }
    }
    return buffer.toString().trim();
  }

  /// Get active API key (from SharedPreferences, AppConfig built-in, or compile-time env)
  static Future<String?> getApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final storedKey = prefs.getString(keyGeminiApiKey);
    if (storedKey != null && storedKey.trim().isNotEmpty) {
      return storedKey.trim();
    }

    // Check AppConfig built-in key
    if (AppConfig.builtInKey.isNotEmpty) {
      return AppConfig.builtInKey;
    }

    return null;
  }

  /// Store API key to SharedPreferences
  static Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    if (key.trim().isEmpty) {
      await prefs.remove(keyGeminiApiKey);
    } else {
      await prefs.setString(keyGeminiApiKey, key.trim());
    }
  }

  /// Nullable helper retained for tools that provide their own error handling.
  static Future<Map<String, dynamic>?> generateJson(
    String prompt, {
    http.Client? client,
    String? apiKey,
    String? model,
  }) async {
    try {
      return await generateJsonOrThrow(
        prompt,
        client: client,
        apiKey: apiKey,
        model: model,
      );
    } on GeminiServiceException {
      return null;
    }
  }

  /// Generate a live reply, preserving the reason when AI is unavailable.
  ///
  /// Each attempt makes one request to the configured model. In particular,
  /// invalid credentials and exhausted quota never trigger a chain of retries.
  static Future<Map<String, dynamic>> generateJsonOrThrow(
    String prompt, {
    http.Client? client,
    String? apiKey,
    String? model,
  }) async {
    final key = (apiKey ?? await getApiKey())?.trim();
    if (key == null || key.isEmpty) {
      throw const GeminiServiceException(
        'Chưa cấu hình Gemini API key. Hãy thêm key trong Hồ sơ hoặc cấu hình AI ở backend.',
        code: 'missing_key',
      );
    }
    final selectedModel = (model ?? _interactiveModel).trim();
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]*$').hasMatch(selectedModel)) {
      throw const GeminiServiceException(
        'Tên model Gemini chưa hợp lệ. Hãy kiểm tra cấu hình GEMINI_MODEL.',
        code: 'invalid_model',
      );
    }

    final requestClient = client ?? http.Client();
    try {
      final response = await requestClient
          .post(
            Uri.https(
              'generativelanguage.googleapis.com',
              '/v1beta/models/$selectedModel:generateContent',
            ),
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': key,
            },
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': prompt},
                  ],
                },
              ],
              'generationConfig': {
                'responseMimeType': 'application/json',
                'temperature': 0.3,
                'maxOutputTokens': 2048,
              },
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw _interactiveError(response);
      }

      try {
        final payload = jsonDecode(utf8.decode(response.bodyBytes));
        if (payload is! Map<String, dynamic>) {
          throw const FormatException('Expected object');
        }
        final raw = _extractText(payload);
        final cleaned = raw
            .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
            .replaceFirst(RegExp(r'\s*```$'), '')
            .trim();
        final parsed = jsonDecode(cleaned);
        if (parsed is! Map<String, dynamic>) {
          throw const FormatException('Expected JSON object');
        }
        return parsed;
      } catch (_) {
        throw const GeminiServiceException(
          'Gemini trả về nội dung chưa hợp lệ. Hãy thử gửi lại câu vừa nói.',
          code: 'invalid_response',
        );
      }
    } on TimeoutException {
      throw const GeminiServiceException(
        'Gemini phản hồi quá lâu. Hãy kiểm tra kết nối và thử lại.',
        code: 'timeout',
      );
    } on http.ClientException {
      throw const GeminiServiceException(
        'Chưa kết nối được Gemini. Hãy kiểm tra mạng và thử lại.',
        code: 'network',
      );
    } finally {
      if (client == null) requestClient.close();
    }
  }

  static GeminiServiceException _interactiveError(http.Response response) {
    var invalidKey = false;
    // Read only structured error codes. Provider messages may echo credentials
    // or request data and must never be shown directly to the learner.
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final error = body is Map ? body['error'] : null;
      if (error is Map) {
        final details = error['details'];
        invalidKey =
            error['status'] == 'UNAUTHENTICATED' ||
            (details is List &&
                details.whereType<Map>().any(
                  (detail) => const {
                    'API_KEY_INVALID',
                    'API_KEY_EXPIRED',
                  }.contains(detail['reason']),
                ));
      }
    } catch (_) {
      // The HTTP status is still enough to provide a safe recovery action.
    }
    if (invalidKey ||
        response.statusCode == 401 ||
        response.statusCode == 403) {
      return const GeminiServiceException(
        'Gemini API key chưa hợp lệ hoặc chưa được cấp quyền. Hãy cập nhật key trong Hồ sơ.',
        code: 'invalid_key',
      );
    }
    if (response.statusCode == 429) {
      return const GeminiServiceException(
        'Gemini đã hết hạn mức hoặc đang giới hạn lượt gọi. Hãy kiểm tra quota/billing hoặc thử lại sau.',
        code: 'quota',
      );
    }
    if (response.statusCode == 404) {
      return const GeminiServiceException(
        'Model Gemini chưa khả dụng. Hãy kiểm tra cấu hình GEMINI_MODEL.',
        code: 'model_unavailable',
      );
    }
    if (response.statusCode >= 500) {
      return const GeminiServiceException(
        'Dịch vụ Gemini đang gián đoạn. Hãy thử lại sau.',
        code: 'service_unavailable',
      );
    }
    return const GeminiServiceException(
      'Gemini chưa xử lý được yêu cầu. Hãy kiểm tra cấu hình AI và thử lại.',
      code: 'request_failed',
    );
  }

  /// Test whether an API key is valid
  static Future<bool> testApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return false;
    for (final model in _textModels.take(3)) {
      try {
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$trimmed',
        );
        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': 'Hello'},
                    ],
                  },
                ],
              }),
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) return true;
      } catch (_) {
        continue;
      }
    }
    return false;
  }

  /// Call Gemini Flash to generate a full 5-Unit Curriculum (30+ lessons)
  static Future<GeminiGenerationResult> generateCurriculumWithGemini(
    SurveyResult survey, {
    String? explicitKey,
  }) async {
    final key = explicitKey ?? await getApiKey();
    if (key == null || key.trim().isEmpty) {
      return GeminiGenerationResult.failure(
        'Chưa có API Key. Vui lòng cấu hình key trong AppConfig hoặc nhập trong giao diện.',
      );
    }

    final prompt =
        """
You are the master curriculum architect for CapyLingo, a Duolingo-style gamified English learning app.
Learner profile:
- Target Goal: ${survey.learningGoal}
- Proficiency Level: ${survey.proficiencyLevel}
- Interests: ${survey.interests.join(', ')}
- Daily Commitment: ${survey.dailyCommitment}

Design an extensive, comprehensive learning roadmap with 5 complete Units (Unit 1 to Unit 5).
Requirements:
1. Provide exactly 5 sequential units (Unit 1, Unit 2, Unit 3, Unit 4, Unit 5).
2. Each unit must have:
   - "id": "U1", "U2", "U3", "U4", "U5"
   - "unit_number": 1, 2, 3, 4, 5
   - "title": Duolingo-style UPPERCASE title (e.g. "UNIT 1: ...")
   - "description": Description in Vietnamese explaining the real-world outcome
   - "color_theme": "green" (Unit 1), "blue" (Unit 2), "purple" (Unit 3), "orange" (Unit 4), "teal" (Unit 5)
   - "nodes": 7 nodes per unit (6 lessons + 1 bonus chest + 1 checkpoint) -> Total 35+ lessons/nodes!
3. CRITICAL: EVERY single lesson node (L1 to L30) and checkpoint MUST have its OWN UNIQUE:
   - "vocab_list": array of 1-2 distinct words specifically matching that lesson's title (word, part_of_speech, ipa, meaning in Vietnamese, example_sentence, example_translation, difficulty_level: "Good")
   - "pronunciation_sentences": array with 1 UNIQUE sentence specifically matching that lesson's topic ("sentence", "ipa", "translation" in Vietnamese, "tip" in Vietnamese explaining which syllable/sound to focus on). NEVER leave vocab_list or pronunciation_sentences empty!
4. Unit 1 node L1 must have is_completed: false, is_active: true (start fresh at Lesson 1). All other nodes is_completed: false, is_active: false.

Return strictly raw JSON adhering to this schema:
{
  "curriculum_title": "string",
  "user_goal": "${survey.learningGoal}",
  "level": "${survey.proficiencyLevel}",
  "daily_minutes": 15,
  "units": [
    {
      "id": "U1",
      "unit_number": 1,
      "title": "UNIT 1: ...",
      "description": "...",
      "icon": "menu_book",
      "color_theme": "green",
      "nodes": [
        {
          "id": "L1",
          "title": "L1 • Greetings",
          "type": "lesson",
          "is_completed": true,
          "is_active": false,
          "vocab_list": [],
          "pronunciation_sentences": []
        }
      ]
    }
  ]
}
""";

    // Use currently active Google AI Studio Gemini models
    String lastError = 'Không thể kết nối với Gemini API';

    for (final model in _textModels) {
      try {
        debugPrint('[GeminiService] Calling model: $model...');
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${key.trim()}',
        );

        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                    ],
                  },
                ],
                'generationConfig': {
                  'responseMimeType': 'application/json',
                  'temperature': 0.7,
                  'maxOutputTokens': 8192,
                },
              }),
            )
            .timeout(const Duration(seconds: 35));

        debugPrint(
          '[GeminiService] $model HTTP Status: ${response.statusCode}',
        );

        if (response.statusCode == 200) {
          final bodyJson =
              jsonDecode(utf8.decode(response.bodyBytes))
                  as Map<String, dynamic>;
          final text = _extractText(bodyJson);
          if (text.isNotEmpty) {
            final cleaned = text
                .replaceAll('```json', '')
                .replaceAll('```', '')
                .trim();
            final roadmapMap = jsonDecode(cleaned) as Map<String, dynamic>;
            final curriculum = CurriculumModel.fromJson(roadmapMap);
            if (curriculum.units.isNotEmpty) {
              debugPrint(
                '[GeminiService] Successfully generated ${curriculum.units.length} units with $model!',
              );
              return GeminiGenerationResult.success(curriculum);
            }
          }
        } else {
          lastError =
              'Gemini API trả về mã lỗi: ${response.statusCode} - ${response.body}';
          debugPrint('[GeminiService Error] $lastError');
        }
      } catch (e) {
        lastError = 'Lỗi gọi $model: $e';
        debugPrint('[GeminiService Exception] $lastError');
        continue;
      }
    }

    return GeminiGenerationResult.failure(lastError);
  }

  /// Expand curriculum by generating the next sequential unit using Gemini
  static Future<CurriculumUnit?> generateNextUnitWithGemini({
    required CurriculumModel current,
    required SurveyResult survey,
  }) async {
    final key = await getApiKey();
    if (key == null || key.trim().isEmpty) return null;

    final nextNum = current.units.length + 1;
    final themes = ['green', 'blue', 'purple', 'orange', 'teal'];
    final nextColor = themes[(nextNum - 1) % themes.length];
    final prevTitles = current.units.map((u) => u.title).join(', ');
    final lastLessonNum = current.units.fold<int>(
      0,
      (sum, u) => sum + u.nodes.where((n) => n.type == 'lesson').length,
    );

    final prompt =
        """
Generate ONLY 1 new advanced Unit (Unit $nextNum) continuing this learner's CapyLingo English curriculum.
Goal: ${survey.learningGoal}
Level: ${survey.proficiencyLevel}
Interests: ${survey.interests.join(', ')}
Previous Units completed: $prevTitles

Requirements:
- "id": "U$nextNum"
- "unit_number": $nextNum
- "title": "UNIT $nextNum: <NEW ADVANCED TOPIC IN UPPERCASE>"
- "description": Vietnamese description of what the user will master
- "color_theme": "$nextColor"
- "nodes": 7 nodes: 5 lessons ("L${lastLessonNum + 1}" to "L${lastLessonNum + 5}"), 1 chest ("chest_u$nextNum"), and 1 checkpoint ("check_u$nextNum").
- Include rich vocab_list and pronunciation_sentences in at least 2 lessons.

Return strictly raw JSON representing this single CurriculumUnit object.
""";

    for (final model in _textModels) {
      try {
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${key.trim()}',
        );

        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                    ],
                  },
                ],
                'generationConfig': {
                  'responseMimeType': 'application/json',
                  'temperature': 0.8,
                  'maxOutputTokens': 4096,
                },
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final bodyJson =
              jsonDecode(utf8.decode(response.bodyBytes))
                  as Map<String, dynamic>;
          final text = _extractText(bodyJson);
          if (text.isNotEmpty) {
            final cleaned = text
                .replaceAll('```json', '')
                .replaceAll('```', '')
                .trim();
            final unitMap = jsonDecode(cleaned) as Map<String, dynamic>;
            return CurriculumUnit.fromJson(unitMap);
          }
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Transcribe recorded microphone audio (WAV/AAC bytes) using Gemini Multimodal Flash.
  static Future<AudioTranscriptionResult> transcribeAudioBytes(
    Uint8List audioBytes, {
    String mimeType = 'audio/wav',
    String languageHint = 'en',
  }) async {
    final key = await getApiKey();
    if (key == null || key.trim().isEmpty) {
      return const AudioTranscriptionResult(
        errorMessage:
            'Chưa có Gemini API Key. Hãy nhấn icon 🔑 trên Trang chủ để nhập key.',
      );
    }
    if (audioBytes.isEmpty) {
      return const AudioTranscriptionResult(text: '');
    }

    final trimmedKey = key.trim();
    final langLabel = languageHint.toLowerCase().startsWith('vi')
        ? 'Vietnamese'
        : 'English';
    final List<Uri> endpoints = [
      for (final model in _audioModels)
        Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$trimmedKey',
        ),
      if (trimmedKey.startsWith('AQ.'))
        for (final model in _audioModels.take(2))
          Uri.parse(
            'https://aiplatform.googleapis.com/v1/publishers/google/models/$model:generateContent?key=$trimmedKey',
          ),
    ];

    String? lastError;
    for (final url in endpoints) {
      try {
        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {
                        'inline_data': {
                          'mime_type': mimeType,
                          'data': base64Encode(audioBytes),
                        },
                      },
                      {
                        'text':
                            'Transcribe ONLY the exact $langLabel words spoken in this audio clip in plain text without quotes or commentary. If silent or no intelligible speech, output only SILENT.',
                      },
                    ],
                  },
                ],
                'generationConfig': {
                  'temperature': 0.0,
                  'maxOutputTokens': 256,
                },
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final bodyJson =
              jsonDecode(utf8.decode(response.bodyBytes))
                  as Map<String, dynamic>;
          final text = _extractText(bodyJson);
          final upper = text.toUpperCase();
          if (text.isEmpty ||
              upper == 'SILENT' ||
              upper == '[SILENT]' ||
              upper == '[SILENCE]' ||
              upper == 'NONE') {
            return const AudioTranscriptionResult(text: '');
          }
          return AudioTranscriptionResult(text: text);
        } else {
          lastError = 'Lỗi Gemini (${response.statusCode})';
          debugPrint(
            '[GeminiService] transcribe HTTP ${response.statusCode}: ${response.body}',
          );
        }
      } catch (e) {
        lastError = 'Lỗi kết nối mạng ($e)';
        debugPrint('[GeminiService] transcribe skipped: $e');
        continue;
      }
    }

    return AudioTranscriptionResult(
      errorMessage: lastError ?? 'Không thể nhận diện giọng nói qua AI.',
    );
  }

  /// Generate a fresh batch of [count] practical English vocabulary words via Gemini AI
  /// excluding any words already present in [excludeWords].
  static Future<List<VocabWord>> generateNewVocabBatch({
    required List<String> excludeWords,
    int count = 5,
    String topicHint = 'daily conversation, travel, work, and modern life',
  }) async {
    final key = await getApiKey();
    if (key == null || key.trim().isEmpty) return [];

    final skipSample = excludeWords.take(45).join(', ');
    final prompt =
        '''
Generate exactly $count fresh, practical English vocabulary words for a Vietnamese learner (topics: $topicHint).
Do NOT include any of these already-learned words: $skipSample.
Keep meanings ultra-concise Vietnamese direct translations (1-4 words, NO parenthetical explanations).

Return strictly a raw JSON array:
[
  {
    "word": "Itinerary",
    "part_of_speech": "noun",
    "ipa": "/aɪˈtɪn.ə.rer.i/",
    "meaning": "Lịch trình chuyến đi",
    "example_sentence": "Let me check our travel itinerary for tomorrow.",
    "example_translation": "Để tôi xem lại lịch trình chuyến đi ngày mai."
  }
]
''';

    for (final model in _textModels) {
      try {
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${key.trim()}',
        );
        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                    ],
                  },
                ],
                'generationConfig': {
                  'responseMimeType': 'application/json',
                  'temperature': 0.85,
                  'maxOutputTokens': 2048,
                },
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (response.statusCode == 200) {
          final bodyJson =
              jsonDecode(utf8.decode(response.bodyBytes))
                  as Map<String, dynamic>;
          final text = _extractText(bodyJson);
          if (text.isEmpty) continue;
          final cleaned = text
              .replaceAll('```json', '')
              .replaceAll('```', '')
              .trim();
          final decoded = jsonDecode(cleaned);
          final list = decoded is List
              ? decoded
              : (decoded is Map && decoded['words'] is List
                    ? decoded['words'] as List
                    : <dynamic>[]);

          final excludeSet = excludeWords
              .map((e) => e.trim().toLowerCase())
              .toSet();
          final results = <VocabWord>[];
          for (final item in list) {
            if (item is! Map) continue;
            final w = (item['word'] ?? '').toString().trim();
            if (w.isEmpty || excludeSet.contains(w.toLowerCase())) continue;
            excludeSet.add(w.toLowerCase());
            final rawMeaning = (item['meaning'] ?? '').toString().trim();
            results.add(
              VocabWord(
                id: 'ai_v_${DateTime.now().millisecondsSinceEpoch}_${results.length}',
                word: w,
                partOfSpeech: (item['part_of_speech'] ?? 'noun')
                    .toString()
                    .trim(),
                ipa: (item['ipa'] ?? '/.../').toString().trim(),
                meaning: DictionaryService.conciseMeaning(rawMeaning),
                exampleSentence: (item['example_sentence'] ?? '')
                    .toString()
                    .trim(),
                exampleTranslation: (item['example_translation'] ?? '')
                    .toString()
                    .trim(),
              ),
            );
          }
          if (results.isNotEmpty) return results;
        }
      } catch (e) {
        debugPrint(
          '[GeminiService] generateNewVocabBatch skipped ($model): $e',
        );
        continue;
      }
    }
    return [];
  }
}
