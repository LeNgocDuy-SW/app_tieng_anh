import 'dart:async';
import 'dart:convert';

import 'package:capylingo/services/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _generated(String text) => http.Response(
  jsonEncode({
    'candidates': [
      {
        'content': {
          'parts': [
            {'thought': true, 'text': 'Internal thought is not an answer.'},
            {'text': text},
          ],
        },
      },
    ],
  }),
  200,
);

TypeMatcher<GeminiServiceException> _errorCode(String code) =>
    isA<GeminiServiceException>().having((error) => error.code, 'code', code);

void main() {
  test(
    'Live JSON uses the documented native endpoint and a header key',
    () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'generativelanguage.googleapis.com');
        expect(
          request.url.path,
          '/v1beta/models/gemini-3.5-flash-lite:generateContent',
        );
        expect(request.url.hasQuery, isFalse);
        expect(request.headers['x-goog-api-key'], 'AQ.test-key');
        final body = jsonDecode(request.body) as Map;
        expect(body['contents'][0]['parts'][0]['text'], 'Learner context');
        expect(
          body['generationConfig']['responseMimeType'],
          'application/json',
        );
        return _generated(
          '{"ai_reply":"You said you visited Hue. What did you enjoy?"}',
        );
      });
      addTearDown(client.close);

      final reply = await GeminiService.generateJsonOrThrow(
        'Learner context',
        client: client,
        apiKey: ' AQ.test-key ',
      );
      expect(reply['ai_reply'], contains('visited Hue'));
    },
  );

  test('A configured model is used without trying other models', () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.url.path, '/v1beta/models/custom-model:generateContent');
      return _generated('```json\n{"ai_reply":"Live reply"}\n```');
    });
    addTearDown(client.close);

    final reply = await GeminiService.generateJsonOrThrow(
      'Context',
      client: client,
      apiKey: 'test-key',
      model: ' custom-model ',
    );
    expect(reply['ai_reply'], 'Live reply');
    expect(requests, 1);
  });

  test('Missing key fails before making a request', () async {
    final client = MockClient((_) async => fail('Must not call Gemini'));
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow('Context', client: client, apiKey: ' '),
      throwsA(_errorCode('missing_key')),
    );
  });

  test('Invalid model fails before making a request', () async {
    final client = MockClient((_) async => fail('Must not call Gemini'));
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow(
        'Context',
        client: client,
        apiKey: 'test-key',
        model: '../other?key=secret',
      ),
      throwsA(_errorCode('invalid_model')),
    );
  });

  for (final status in [400, 401, 403]) {
    test(
      'Invalid key HTTP $status reports an actionable error without retry',
      () async {
        var requests = 0;
        final client = MockClient((_) async {
          requests++;
          return http.Response(
            jsonEncode({
              'error': {
                'message': 'Do not expose key super-secret or provider text',
                'details': [
                  {'reason': 'API_KEY_INVALID'},
                ],
              },
            }),
            status,
          );
        });
        addTearDown(client.close);
        await expectLater(
          GeminiService.generateJsonOrThrow(
            'Context',
            client: client,
            apiKey: 'super-secret',
          ),
          throwsA(
            _errorCode('invalid_key').having(
              (error) => error.toString(),
              'safe message',
              isNot(contains('super-secret')),
            ),
          ),
        );
        expect(requests, 1);
      },
    );
  }

  for (final entry in {
    429: 'quota',
    404: 'model_unavailable',
    503: 'service_unavailable',
    400: 'request_failed',
  }.entries) {
    test('HTTP ${entry.key} is reported without hidden retries', () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('Provider message must not be exposed', entry.key);
      });
      addTearDown(client.close);
      await expectLater(
        GeminiService.generateJsonOrThrow(
          'Context',
          client: client,
          apiKey: 'test-key',
        ),
        throwsA(_errorCode(entry.value)),
      );
      expect(requests, 1);
    });
  }

  for (final text in ['', 'not json', '[]']) {
    test(
      'Invalid or empty generated JSON is a visible failure: "$text"',
      () async {
        final client = MockClient((_) async => _generated(text));
        addTearDown(client.close);
        await expectLater(
          GeminiService.generateJsonOrThrow(
            'Context',
            client: client,
            apiKey: 'test-key',
          ),
          throwsA(_errorCode('invalid_response')),
        );
      },
    );
  }

  test('A blocked response with no candidates is a visible failure', () async {
    final client = MockClient(
      (_) async => http.Response('{"candidates":[]}', 200),
    );
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow(
        'Context',
        client: client,
        apiKey: 'test-key',
      ),
      throwsA(_errorCode('invalid_response')),
    );
  });

  test('Malformed provider response is a visible failure', () async {
    final client = MockClient(
      (_) async => http.Response('{"candidates":"bad"}', 200),
    );
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow(
        'Context',
        client: client,
        apiKey: 'test-key',
      ),
      throwsA(_errorCode('invalid_response')),
    );
  });

  test('Network errors do not expose request details', () async {
    final client = MockClient(
      (_) async => throw http.ClientException('super-secret'),
    );
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow(
        'Context',
        client: client,
        apiKey: 'super-secret',
      ),
      throwsA(
        _errorCode('network').having(
          (error) => error.toString(),
          'safe message',
          isNot(contains('super-secret')),
        ),
      ),
    );
  });

  test('Timeouts report a recoverable error', () async {
    final client = MockClient((_) async => throw TimeoutException('timeout'));
    addTearDown(client.close);
    await expectLater(
      GeminiService.generateJsonOrThrow(
        'Context',
        client: client,
        apiKey: 'test-key',
      ),
      throwsA(_errorCode('timeout')),
    );
  });

  test(
    'Nullable JSON helper preserves the existing null-on-error contract',
    () async {
      final client = MockClient(
        (_) async => http.Response('Quota exceeded', 429),
      );
      addTearDown(client.close);
      expect(
        await GeminiService.generateJson(
          'Context',
          client: client,
          apiKey: 'test-key',
        ),
        isNull,
      );
    },
  );
}
