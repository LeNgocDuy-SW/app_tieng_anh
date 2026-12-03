import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/models/communication_challenge.dart';
import 'package:capylingo/providers/challenge_history_provider.dart';
import 'package:capylingo/services/challenge_service.dart';
import 'package:capylingo/services/api_client.dart';

const transcript = [
  {
    'role': 'assistant',
    'content': 'The standard room costs 95 dollars with breakfast.',
  },
  {
    'role': 'user',
    'content': 'My budget is 100 dollars. Is breakfast included?',
  },
  {'role': 'assistant', 'content': 'Yes. How long will you stay?'},
  {'role': 'user', 'content': 'I will take the standard room for two nights.'},
];

Map<String, dynamic> evaluationJson() => {
  'criteria': [
    {
      'id': 'budget',
      'achieved': true,
      'evidence': 'My budget is 100 dollars.',
      'feedback': 'Đã nêu ngân sách.',
    },
    {
      'id': 'breakfast',
      'achieved': true,
      'evidence': 'Is breakfast included?',
      'feedback': 'Đã hỏi bữa sáng.',
    },
    {
      'id': 'booking',
      'achieved': true,
      'evidence': 'I will take the standard room for two nights.',
      'feedback': 'Đã chọn hai đêm.',
    },
  ],
  'summary': 'Đạt các mục tiêu.',
  'next_try': ['Could you confirm the total price?'],
};

ChallengeAttempt attempt(String id) => ChallengeAttempt(
  id: id,
  completedAt: DateTime(2026, 11, 29),
  history: transcript,
  evaluation: ChallengeEvaluation.fromJson(
    evaluationJson(),
    challengeId: 'hotel',
    history: transcript,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('derived outcome ignores provider-supplied score and success', () {
    final json = evaluationJson();
    (json['criteria'] as List)[2] = {
      'id': 'booking',
      'achieved': false,
      'evidence': '',
      'feedback': 'Chưa xác nhận hai đêm.',
    };
    json['score'] = 100;
    json['success'] = true;
    final evaluation = ChallengeEvaluation.fromJson(
      json,
      challengeId: 'hotel',
      history: transcript,
    );
    expect(evaluation.score, 67);
    expect(evaluation.success, false);
  });

  test(
    'does not award credit for assistant-only facts or fabricated evidence',
    () {
      final json = evaluationJson();
      (json['criteria'] as List)[0]['evidence'] =
          'The standard room costs 95 dollars with breakfast.';
      expect(
        () => ChallengeEvaluation.fromJson(
          json,
          challengeId: 'hotel',
          history: transcript,
        ),
        throwsFormatException,
      );
    },
  );

  test('rejects missing rubric and evaluation for another scenario', () {
    final json = evaluationJson();
    (json['criteria'] as List).removeLast();
    expect(
      () => ChallengeEvaluation.fromJson(
        json,
        challengeId: 'hotel',
        history: transcript,
      ),
      throwsFormatException,
    );
    final wrongScene = evaluationJson()..['challenge_id'] = 'train';
    expect(
      () => ChallengeEvaluation.fromJson(
        wrongScene,
        challengeId: 'hotel',
        history: transcript,
      ),
      throwsFormatException,
    );
  });

  test(
    'valid backend evaluation does not trigger a second provider request',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/challenges/evaluate');
        expect(jsonDecode(request.body)['conversation_history'], transcript);
        return http.Response(jsonEncode(evaluationJson()), 200);
      });
      addTearDown(client.close);
      final result = await ChallengeService.evaluate(
        challenge: CommunicationChallenge.byId('hotel'),
        history: transcript,
        client: client,
        generator: (_) async => throw StateError('Unexpected extra AI request'),
      );
      expect(result.success, true);
    },
  );

  test('fewer than two learner turns never contact AI', () async {
    final client = MockClient(
      (_) async => throw StateError('Must not request'),
    );
    addTearDown(client.close);
    await expectLater(
      ChallengeService.evaluate(
        challenge: CommunicationChallenge.byId('hotel'),
        history: transcript.take(2).toList(),
        client: client,
      ),
      throwsA(isA<RoleplayException>()),
    );
  });

  test(
    'backend failure can use configured generator but never fabricate an outcome',
    () async {
      final client = MockClient(
        (_) async =>
            http.Response(jsonEncode({'detail': 'Backend unavailable'}), 503),
      );
      addTearDown(client.close);
      final evaluation = await ChallengeService.evaluate(
        challenge: CommunicationChallenge.byId('hotel'),
        history: transcript,
        client: client,
        generator: (_) async => evaluationJson(),
      );
      expect(evaluation.success, true);
      await expectLater(
        ChallengeService.evaluate(
          challenge: CommunicationChallenge.byId('hotel'),
          history: transcript,
          client: client,
          generator: (_) async => {
            'criteria': [],
            'summary': 'Everything is fine',
            'next_try': [],
          },
        ),
        throwsA(isA<RoleplayException>()),
      );
    },
  );

  test('missing AI and backend error remain actionable', () async {
    final client = MockClient(
      (_) async =>
          http.Response(jsonEncode({'detail': 'Gemini đang quá tải.'}), 503),
    );
    addTearDown(client.close);
    await expectLater(
      ChallengeService.evaluate(
        challenge: CommunicationChallenge.byId('hotel'),
        history: transcript,
        client: client,
      ),
      throwsA(
        isA<RoleplayException>().having(
          (error) => error.message,
          'message',
          contains('quá tải'),
        ),
      ),
    );
  });

  test('history persists once and isolates attempts by account', () async {
    SharedPreferences.setMockInitialValues({
      'auth_is_logged_in': true,
      'auth_current_username': 'alice',
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(challengeHistoryProvider.notifier);
    await notifier.reloadForCurrentUser();
    await notifier.save(attempt('first'), accountScope: 'u_alice_');
    await notifier.save(attempt('first'), accountScope: 'u_alice_');
    expect(container.read(challengeHistoryProvider).attempts.length, 1);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_current_username', 'bob');
    await notifier.reloadForCurrentUser();
    expect(container.read(challengeHistoryProvider).attempts, isEmpty);
    await notifier.save(attempt('late'), accountScope: 'u_alice_');
    expect(container.read(challengeHistoryProvider).attempts, isEmpty);
    await prefs.setString('auth_current_username', 'alice');
    await notifier.reloadForCurrentUser();
    expect(
      container.read(challengeHistoryProvider).attempts.single.id,
      'first',
    );
    expect(prefs.getString('u_bob_challenge_attempts_v1'), isNull);
  });
}
