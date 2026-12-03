import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/models/curriculum_model.dart';
import 'package:capylingo/providers/curriculum_provider.dart';
import 'package:capylingo/providers/user_stats_provider.dart';
import 'package:capylingo/screens/chat/ai_roleplay_screen.dart';
import 'package:capylingo/services/api_client.dart';

class _TestCurriculum extends CurriculumNotifier {
  @override
  CurriculumModel? build() => CurriculumModel(
    curriculumTitle: 'Test roadmap',
    userGoal: 'Travel',
    level: 'B1',
    dailyMinutes: 15,
    units: [
      CurriculumUnit(
        id: 'u1',
        unitNumber: 1,
        title: 'First unit',
        description: '',
        nodes: [
          CurriculumNode(id: 'L1', title: 'Previous lesson', isCompleted: true),
        ],
      ),
      CurriculumUnit(
        id: 'u2',
        unitNumber: 2,
        title: 'Second unit',
        description: '',
        nodes: [
          CurriculumNode(
            id: 'L9',
            title: 'Dinner plans',
            isActive: true,
            roleplayScenario: RoleplayScenarioModel(
              scenarioTitle: 'Restaurant reservation',
              aiRole: 'Restaurant host',
              aiOpeningMessage: 'Hello! Would you like to make a reservation?',
              missionWords: ['book a table', 'tonight'],
              suggestedHints: ["I'd like to book a table tonight."],
            ),
          ),
        ],
      ),
    ],
  );
}

Future<ProviderContainer> _mountChat(
  WidgetTester tester,
  RoleplayMessageSender sender,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    overrides: [
      curriculumProvider.overrideWith(_TestCurriculum.new),
      roleplayMessageSenderProvider.overrideWithValue(sender),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: AiRoleplayScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets(
    'Roleplay uses active second-unit scenario and blocks duplicate sends',
    (tester) async {
      final response = Completer<Map<String, dynamic>>();
      var requests = 0;
      String? sentScenario;
      List<String>? sentWords;
      final container = await _mountChat(tester, ({
        required scenario,
        required userMessage,
        required missionWords,
        required history,
      }) {
        requests++;
        sentScenario = scenario;
        sentWords = missionWords;
        expect(
          history.where((message) => message['role'] == 'user').length,
          requests,
        );
        return response.future;
      });
      expect(find.text('Restaurant reservation'), findsOneWidget);
      expect(
        find.text('Hello! Would you like to make a reservation?'),
        findsOneWidget,
      );
      expect(find.text('0/2'), findsOneWidget);
      expect(find.textContaining('Tokyo'), findsNothing);
      final initialGems = container.read(userStatsProvider).gems;

      await tester.tap(find.byTooltip('Nhập câu trả lời'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        "I'd like to book a table tonight.",
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      expect(requests, 1);
      expect(sentScenario, contains('Restaurant reservation'));
      expect(sentWords, ['book a table', 'tonight']);
      response.complete({
        'ai_reply': 'Of course! What time would you like to arrive?',
        'suggested_hints': ['At seven, please.'],
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('2/2'), findsOneWidget);
      expect(container.read(userStatsProvider).gems, initialGems + 20);
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        "I'd like to book a table tonight.",
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(requests, 2);
      expect(container.read(userStatsProvider).gems, initialGems + 20);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Failed reply can be retried without duplicating the user message',
    (tester) async {
      var requests = 0;
      await _mountChat(tester, ({
        required scenario,
        required userMessage,
        required missionWords,
        required history,
      }) async {
        requests++;
        if (requests == 1) throw StateError('Network unavailable');
        return {
          'ai_reply': 'Welcome! How can I help?',
          'suggested_hints': ['A table for two, please.'],
        };
      });
      await tester.tap(find.byTooltip('Nhập câu trả lời'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        'Hello there',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      expect(find.text('Thử lại'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(requests, 2);
      expect(find.text('Hello there'), findsOneWidget);
      expect(find.text('Welcome! How can I help?'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'AI configuration errors stay visible and retry preserves context',
    (tester) async {
      var requests = 0;
      await _mountChat(tester, ({
        required scenario,
        required userMessage,
        required missionWords,
        required history,
      }) async {
        requests++;
        expect(userMessage, 'Do you have a vegetarian menu?');
        expect(history.where((item) => item['role'] == 'user'), hasLength(1));
        if (requests == 1) {
          throw const RoleplayException(
            'Gemini API key chưa hợp lệ. Kiểm tra key trong Hồ sơ rồi thử lại.',
          );
        }
        return {
          'ai_reply':
              'Yes! We have several vegetarian dishes. What do you enjoy eating?',
        };
      });
      await tester.tap(find.byTooltip('Nhập câu trả lời'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        'Do you have a vegetarian menu?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Gemini API key chưa hợp lệ'), findsOneWidget);
      expect(find.text('Do you have a vegetarian menu?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('Gemini API key chưa hợp lệ'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.textContaining('several vegetarian dishes'), findsOneWidget);
      expect(find.textContaining('Gemini API key chưa hợp lệ'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Do you have a vegetarian menu?'),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Do you have a vegetarian menu?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('Demo responses are not added as messages from the AI', (
    tester,
  ) async {
    await _mountChat(
      tester,
      ({
        required scenario,
        required userMessage,
        required missionWords,
        required history,
      }) async => {
        'ai_reply': 'Canned response that ignores the learner',
        'is_demo': true,
      },
    );
    await tester.tap(find.byTooltip('Nhập câu trả lời'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('roleplay-message-input')),
      'Do you have a vegetarian menu?',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('roleplay-send-button')));
    await tester.pumpAndSettle();
    expect(find.text('Canned response that ignores the learner'), findsNothing);
    expect(find.textContaining('Chưa kết nối được AI thật'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text('Do you have a vegetarian menu?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
