import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:capylingo/services/api_client.dart';
import 'package:capylingo/services/gemini_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Without a profile key, the backend configuration error is preserved',
    () async {
      const detail =
          'Chưa cấu hình AI hội thoại. Thêm GEMINI_API_KEY vào backend/.env rồi khởi động lại backend.';
      final client = MockClient(
        (_) async => http.Response.bytes(utf8.encode(jsonEncode({'detail': detail})), 503),
      );
      addTearDown(client.close);
      await expectLater(
        ApiClient.sendRoleplayMessage(
          scenario: 'Coffee shop',
          userMessage: 'Do you have herbal tea?',
          missionWords: [],
          history: [],
          client: client,
        ),
        throwsA(
          isA<RoleplayException>().having(
            (error) => error.message,
            'message',
            detail,
          ),
        ),
      );
    },
  );

  test(
    'Live key errors are shown without being replaced by a sample',
    () async {
      final client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      addTearDown(client.close);
      const message =
          'Gemini API key chưa hợp lệ. Hãy cập nhật key trong Hồ sơ.';
      await expectLater(
        ApiClient.sendRoleplayMessage(
          scenario: 'Coffee shop',
          userMessage: 'Do you have herbal tea?',
          missionWords: [],
          history: [],
          client: client,
          jsonGenerator: (_) async =>
              throw const GeminiServiceException(message, code: 'invalid_key'),
        ),
        throwsA(
          isA<RoleplayException>().having(
            (error) => error.message,
            'message',
            message,
          ),
        ),
      );
    },
  );

  test(
    'Live backend roleplay uses supplied scenario and does not call another model',
    () async {
      final client = MockClient((request) async {
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        expect(sent['scenario'], 'Coffee shop');
        expect(sent['user_message'], 'A coffee, please.');
        return http.Response(
          jsonEncode({
            'ai_reply': 'What size would you like?',
            'is_demo': false,
          }),
          200,
        );
      });
      final result = await ApiClient.sendRoleplayMessage(
        scenario: 'Coffee shop',
        userMessage: 'A coffee, please.',
        missionWords: ['coffee'],
        history: [],
        client: client,
        jsonGenerator: (_) async =>
            throw StateError('Must not call a live generator'),
      );
      expect(result['ai_reply'], 'What size would you like?');
      expect(result['mission_words_used'], ['coffee']);
      expect(result['is_demo'], isFalse);
      client.close();
    },
  );

  test(
    'Demo backend can use configured live generation with scenario and history',
    () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'ai_reply': 'old sample', 'is_demo': true}),
          200,
        ),
      );
      final result = await ApiClient.sendRoleplayMessage(
        scenario: 'Restaurant reservation',
        userMessage: 'A table for two, please.',
        missionWords: ['table'],
        history: [
          {'role': 'user', 'content': 'A table for two, please.'},
        ],
        client: client,
        jsonGenerator: (prompt) async {
          expect(prompt, contains('Restaurant reservation'));
          expect(prompt, contains('A table for two, please.'));
          return {
            'ai_reply': 'What time would you like to arrive?',
            'suggested_hints': ['At seven, please.'],
          };
        },
      );
      expect(result['ai_reply'], 'What time would you like to arrive?');
      expect(result['is_demo'], isFalse);
      client.close();
    },
  );

  test(
    'Offline AI reports failure instead of inventing a scripted conversation',
    () async {
      final client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      await expectLater(
        ApiClient.sendRoleplayMessage(
          scenario: 'Hotel reservation',
          userMessage: 'The education course starts tonight.',
          missionWords: ['cat', 'tonight'],
          history: [],
          client: client,
          jsonGenerator: (_) async => null,
        ),
        throwsA(isA<RoleplayException>()),
      );
      client.close();
    },
  );

  test('Scripted responses from either service are rejected', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'ai_reply': 'Backend sample', 'is_demo': true}),
        200,
      ),
    );
    addTearDown(client.close);
    await expectLater(
      ApiClient.sendRoleplayMessage(
        scenario: 'Coffee shop',
        userMessage: 'Can I order tea instead?',
        missionWords: ['tea'],
        history: [],
        client: client,
        jsonGenerator: (_) async => {
          'ai_reply': 'Another sample',
          'is_demo': true,
        },
      ),
      throwsA(isA<RoleplayException>()),
    );
  });

  test(
    'Failed backend uses real generation with the full conversation context',
    () async {
      final history = [
        {'role': 'model', 'content': 'What would you like to drink?'},
        {
          'role': 'user',
          'content': 'I cannot have caffeine. Do you have herbal tea?',
        },
      ];
      final client = MockClient((request) async {
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        expect(sent['conversation_history'], history);
        return http.Response(jsonEncode({'detail': 'AI unavailable'}), 503);
      });
      addTearDown(client.close);
      final result = await ApiClient.sendRoleplayMessage(
        scenario: 'Coffee shop',
        userMessage: history.last['content']!,
        missionWords: ['tea', 'cat'],
        history: history,
        client: client,
        jsonGenerator: (prompt) async {
          expect(prompt, contains(jsonEncode(history)));
          expect(prompt, contains('I cannot have caffeine'));
          return {
            'ai_reply':
                'Yes, we have caffeine-free chamomile tea. Would you like a cup?',
          };
        },
      );
      expect(result['ai_reply'], contains('chamomile'));
      expect(result['mission_words_used'], ['tea']);
      expect(result['is_demo'], isFalse);
    },
  );

  test(
    'A live backend reply taking over four seconds is still accepted',
    () async {
      final client = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 4100));
        return http.Response(
          jsonEncode({'ai_reply': 'We have herbal tea.'}),
          200,
        );
      });
      addTearDown(client.close);
      final result = await ApiClient.sendRoleplayMessage(
        scenario: 'Coffee shop',
        userMessage: 'Do you have herbal tea?',
        missionWords: ['tea'],
        history: [],
        client: client,
        jsonGenerator: (_) async =>
            throw StateError('Do not discard a live reply'),
      );
      expect(result['ai_reply'], 'We have herbal tea.');
      expect(result['is_demo'], isFalse);
    },
  );

  for (final reply in [null, '', '   ', 42]) {
    test(
      'Invalid backend reply $reply cannot masquerade as an AI reply',
      () async {
        final client = MockClient(
          (_) async => http.Response(jsonEncode({'ai_reply': reply}), 200),
        );
        addTearDown(client.close);
        await expectLater(
          ApiClient.sendRoleplayMessage(
            scenario: 'General conversation',
            userMessage: 'Hello!',
            missionWords: ['hello'],
            history: [],
            client: client,
            jsonGenerator: (_) async => null,
          ),
          throwsA(isA<RoleplayException>()),
        );
      },
    );
  }
}
