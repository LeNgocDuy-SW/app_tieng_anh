import 'dart:async';
import 'dart:io';

import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/models/curriculum_model.dart';
import 'package:capylingo/providers/curriculum_provider.dart';
import 'package:capylingo/providers/user_stats_provider.dart';
import 'package:capylingo/screens/chat/ai_roleplay_screen.dart';
import 'package:capylingo/services/realtime_voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PracticeCurriculum extends CurriculumNotifier {
  @override
  CurriculumModel? build() => CurriculumModel(
    curriculumTitle: 'Speaking practice',
    userGoal: 'Travel',
    level: 'B1',
    dailyMinutes: 15,
    units: [
      CurriculumUnit(
        id: 'dining',
        unitNumber: 1,
        title: 'Dining out',
        description: '',
        nodes: [
          CurriculumNode(
            id: 'dinner',
            title: 'Dinner plans',
            isActive: true,
            roleplayScenario: RoleplayScenarioModel(
              scenarioTitle: 'Restaurant reservation',
              aiRole: 'Restaurant host',
              aiOpeningMessage: 'Welcome! How can I help?',
              missionWords: ['book a table', 'tonight'],
              suggestedHints: ["I'd like to book a table tonight."],
            ),
          ),
        ],
      ),
    ],
  );
}

class _FakeVoiceClient implements RealtimeVoiceClient {
  @override
  final bool supported;
  final starts = <Map<String, dynamic>>[];
  final callbacks = <RealtimeVoiceEvent>[];
  final muteChanges = <bool>[];
  int stopCount = 0;
  Completer<void>? pendingStart;

  _FakeVoiceClient({this.supported = true});

  @override
  Future<void> start(
    Map<String, dynamic> options,
    RealtimeVoiceEvent onEvent,
  ) async {
    starts.add(options);
    callbacks.add(onEvent);
    await pendingStart?.future;
  }

  void emit(Map<String, dynamic> event) => callbacks.last(event);

  @override
  void setMuted(bool muted) => muteChanges.add(muted);

  @override
  void stop() => stopCount++;
}

class _ChatFixture {
  final ProviderContainer container;
  final _FakeVoiceClient voice;
  final ValueNotifier<bool> visible;
  int restRequests = 0;

  _ChatFixture(this.container, this.voice, this.visible);
}

Future<_ChatFixture> _mountChat(
  WidgetTester tester, {
  _FakeVoiceClient? voice,
  Size size = const Size(390, 960),
  double textScale = 1,
  bool failFirstReply = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final client = voice ?? _FakeVoiceClient();
  final visible = ValueNotifier(true);
  late _ChatFixture fixture;
  final container = ProviderContainer(
    overrides: [
      curriculumProvider.overrideWith(_PracticeCurriculum.new),
      realtimeVoiceClientProvider.overrideWithValue(() => client),
      roleplayMessageSenderProvider.overrideWithValue(({
        required scenario,
        required userMessage,
        required missionWords,
        required history,
      }) async {
        fixture.restRequests++;
        if (failFirstReply && fixture.restRequests == 1) {
          throw StateError('AI unavailable');
        }
        return {'ai_reply': 'Sure! Tell me more.'};
      }),
    ],
  );
  fixture = _ChatFixture(container, client, visible);
  addTearDown(container.dispose);
  addTearDown(visible.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: const AiRoleplayScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return fixture;
}

Future<void> _startCall(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('realtime-start')));
  await tester.pump();
  await tester.pump();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUpAll(() async {
    final font = FontLoader('CapySans');
    for (final weight in ['regular', 'medium', 'bold', 'black']) {
      font.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/roboto-$weight.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await font.load();
  });

  testWidgets(
    'Realtime uses lesson context and counts each final user transcript once without REST chat',
    (tester) async {
      final fixture = await _mountChat(tester);
      final gemsBefore = fixture.container.read(userStatsProvider).gems;
      final voice = fixture.voice;
      await _startCall(tester);

      expect(voice.starts, hasLength(1));
      expect(voice.starts.single['scenario'], 'Restaurant reservation');
      expect(voice.starts.single['role'], 'Restaurant host');
      expect(voice.starts.single['level'], 'B1');
      expect(voice.starts.single['missionWords'], ['book a table', 'tonight']);
      expect(voice.starts.single['opening'], 'Welcome! How can I help?');
      expect(find.text('Đang kết nối với Capy…'), findsOneWidget);
      expect(find.byKey(const Key('realtime-start')), findsNothing);

      voice.emit({'type': 'status', 'status': 'listening'});
      await tester.pump();
      expect(find.text('Capy đang nghe · Cứ nói tự nhiên nhé'), findsOneWidget);
      voice.emit({
        'type': 'transcript',
        'id': 'ai-1',
        'isUser': false,
        'text': 'You can book a table tonight.',
      });
      await tester.pump();
      expect(find.text('0/2'), findsOneWidget);
      expect(fixture.container.read(userStatsProvider).gems, gemsBefore);

      // Partial transcripts never complete a mission or create a message.
      voice.emit({
        'type': 'transcript.delta',
        'id': 'user-1',
        'isUser': true,
        'text': 'Could I book a table tonight?',
      });
      await tester.pump();
      expect(find.text('0/2'), findsOneWidget);
      final firstTurn = {
        'type': 'transcript',
        'id': 'user-1',
        'isUser': true,
        'text': 'Could I book a table?',
      };
      voice.emit(firstTurn);
      voice.emit(firstTurn);
      await tester.pump();
      await tester.pump();
      expect(find.text('Could I book a table?'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);

      final secondTurn = {
        'type': 'transcript',
        'id': 'user-2',
        'isUser': true,
        'text': 'Tonight, please.',
      };
      voice.emit(secondTurn);
      voice.emit(secondTurn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Tonight, please.'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);
      expect(fixture.container.read(userStatsProvider).gems, gemsBefore + 20);
      expect(fixture.restRequests, 0);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets(
    'The first live AI transcript replaces the seeded opening even when its wording changes',
    (tester) async {
      for (final opening in [
        'Welcome! How can I help?',
        'Hello! What time would you like to arrive?',
      ]) {
        final fixture = await _mountChat(tester);
        expect(find.text('Welcome! How can I help?'), findsOneWidget);
        await _startCall(tester);
        expect(find.text('Welcome! How can I help?'), findsOneWidget);

        final transcript = {
          'type': 'transcript',
          'id': 'actual-opening',
          'isUser': false,
          'text': opening,
        };
        fixture.voice.emit(transcript);
        fixture.voice.emit(transcript);
        await tester.pump();
        expect(find.text(opening), findsOneWidget);
        if (opening != 'Welcome! How can I help?') {
          expect(find.text('Welcome! How can I help?'), findsNothing);
        }

        fixture.voice.emit({
          'type': 'transcript',
          'id': 'next-ai-turn',
          'isUser': false,
          'text': 'How many people are joining you?',
        });
        await tester.pump();
        expect(find.text(opening), findsOneWidget);
        expect(find.text('How many people are joining you?'), findsOneWidget);
        expect(fixture.restRequests, 0);
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      }
    },
  );

  testWidgets(
    'A live AI transcript preserves the opening when learner history already exists',
    (tester) async {
      final fixture = await _mountChat(tester);
      await _startCall(tester);
      fixture.voice.emit({
        'type': 'transcript',
        'id': 'user-before-opening',
        'isUser': true,
        'text': 'Hello, I have a question.',
      });
      fixture.voice.emit({
        'type': 'transcript',
        'id': 'first-ai-after-learner',
        'isUser': false,
        'text': 'Of course. What would you like to know?',
      });
      await tester.pump();
      expect(find.text('Welcome! How can I help?'), findsOneWidget);
      expect(find.text('Hello, I have a question.'), findsOneWidget);
      expect(find.text('Of course. What would you like to know?'), findsOneWidget);
      expect(fixture.restRequests, 0);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets(
    'Realtime mute and end controls release the call and reject late transcripts',
    (tester) async {
      final fixture = await _mountChat(tester);
      await _startCall(tester);
      fixture.voice.emit({'type': 'status', 'status': 'listening'});
      await tester.pump();

      await tester.tap(find.byTooltip('Tắt micro'));
      await tester.pump();
      expect(fixture.voice.muteChanges, [true]);
      expect(find.text('Micro đang tắt'), findsOneWidget);
      await tester.tap(find.byTooltip('Bật micro'));
      await tester.pump();
      expect(fixture.voice.muteChanges, [true, false]);
      expect(find.text('Capy đang nghe · Cứ nói tự nhiên nhé'), findsOneWidget);

      final stopCount = fixture.voice.stopCount;
      final staleCallback = fixture.voice.callbacks.single;
      await tester.tap(find.byKey(const Key('realtime-end')));
      await tester.pump();
      expect(fixture.voice.stopCount, stopCount + 1);
      expect(find.byKey(const Key('realtime-start')), findsOneWidget);
      staleCallback({
        'type': 'transcript',
        'id': 'too-late',
        'isUser': true,
        'text': 'I will book a table tonight.',
      });
      await tester.pump();
      expect(find.text('I will book a table tonight.'), findsNothing);
      expect(find.text('0/2'), findsOneWidget);
      expect(fixture.restRequests, 0);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets(
    'Hiding the retained tab and disposing the screen both stop realtime media',
    (tester) async {
      final fixture = await _mountChat(tester);
      await _startCall(tester);
      final beforeHide = fixture.voice.stopCount;
      final hiddenCallback = fixture.voice.callbacks.single;
      fixture.visible.value = false;
      await tester.pump();
      expect(fixture.voice.stopCount, beforeHide + 1);
      hiddenCallback({'type': 'status', 'status': 'speaking'});
      hiddenCallback({
        'type': 'transcript',
        'id': 'hidden-transcript',
        'isUser': true,
        'text': 'Hidden microphone words',
      });
      fixture.visible.value = true;
      await tester.pump();
      expect(find.byKey(const Key('realtime-start')), findsOneWidget);
      expect(find.text('Hidden microphone words'), findsNothing);

      await _startCall(tester);
      final disposedCallback = fixture.voice.callbacks.last;
      final beforeDispose = fixture.voice.stopCount;
      await _unmount(tester);
      expect(fixture.voice.stopCount, beforeDispose + 1);
      disposedCallback({'type': 'status', 'status': 'listening'});
      await tester.pump();
      expect(fixture.restRequests, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cancelling a pending connection prevents a late start from reviving the call',
    (tester) async {
      final voice = _FakeVoiceClient()..pendingStart = Completer<void>();
      final fixture = await _mountChat(tester, voice: voice);
      await _startCall(tester);
      expect(find.text('Hủy kết nối'), findsOneWidget);
      final stoppedAt = voice.stopCount;
      final lateCallback = voice.callbacks.single;
      await tester.tap(find.byKey(const Key('realtime-end')));
      await tester.pump();
      expect(voice.stopCount, stoppedAt + 1);
      voice.pendingStart!.complete();
      lateCallback({'type': 'status', 'status': 'listening'});
      await tester.pump();
      expect(find.byKey(const Key('realtime-start')), findsOneWidget);
      expect(find.byKey(const Key('realtime-status')), findsNothing);
      expect(find.text('Welcome! How can I help?'), findsOneWidget);
      expect(fixture.restRequests, 0);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets(
    'Realtime errors support retry and keyboard fallback without losing control',
    (tester) async {
      final fixture = await _mountChat(tester);
      await _startCall(tester);
      final failedCallback = fixture.voice.callbacks.single;
      final beforeError = fixture.voice.stopCount;
      fixture.voice.emit({
        'type': 'error',
        'message': 'Hãy cấp quyền micro để bắt đầu.',
      });
      await tester.pump();
      expect(fixture.voice.stopCount, beforeError + 1);
      expect(find.text('Hãy cấp quyền micro để bắt đầu.'), findsOneWidget);
      expect(find.byKey(const Key('realtime-start')), findsOneWidget);
      expect(find.text('Welcome! How can I help?'), findsOneWidget);

      await _startCall(tester);
      expect(fixture.voice.starts, hasLength(2));
      failedCallback({'type': 'error', 'message': 'Stale failure'});
      fixture.voice.emit({'type': 'status', 'status': 'listening'});
      await tester.pump();
      expect(find.text('Stale failure'), findsNothing);
      expect(find.text('Capy đang nghe · Cứ nói tự nhiên nhé'), findsOneWidget);
      fixture.voice.emit({
        'type': 'error',
        'message': 'Kết nối bị gián đoạn. Hãy thử lại.',
      });
      await tester.pump();
      await tester.tap(find.byTooltip('Nhập câu trả lời'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        'Hello from the keyboard',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      await tester.pump();
      expect(fixture.restRequests, 1);
      expect(find.text('Sure! Tell me more.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets(
    'A failed text reply cannot retry while a realtime call uses the microphone',
    (tester) async {
      final fixture = await _mountChat(tester, failFirstReply: true);
      await tester.tap(find.byTooltip('Nhập câu trả lời'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('roleplay-message-input')),
        'Hello again',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('roleplay-send-button')));
      await tester.pump();
      expect(fixture.restRequests, 1);
      expect(find.text('Thử lại'), findsOneWidget);
      await _startCall(tester);
      final retry = find.widgetWithText(TextButton, 'Thử lại');
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      await tester.tap(retry);
      await tester.pump();
      expect(fixture.restRequests, 1);
      await tester.tap(find.byKey(const Key('realtime-end')));
      await tester.pump();
      expect(tester.widget<TextButton>(retry).onPressed, isNotNull);
      await tester.tap(retry);
      await tester.pump();
      expect(fixture.restRequests, 2);
      expect(find.text('Hello again'), findsOneWidget);
      expect(find.text('Sure! Tell me more.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets('Unsupported platforms retain keyboard practice', (tester) async {
    final fixture = await _mountChat(
      tester,
      voice: _FakeVoiceClient(supported: false),
    );
    expect(find.byKey(const Key('realtime-start')), findsNothing);
    await tester.tap(find.byTooltip('Nhập câu trả lời'));
    await tester.pump();
    expect(find.byKey(const Key('roleplay-message-input')), findsOneWidget);
    expect(fixture.voice.starts, isEmpty);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  for (final (size, textScale) in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.0),
    (const Size(320, 640), 1.5),
    (const Size(390, 844), 2.0),
    (const Size(844, 390), 2.0),
  ]) {
    testWidgets(
      'Realtime call controls fit ${size.width.toInt()}x${size.height.toInt()} with ${textScale}x text',
      (tester) async {
        final fixture = await _mountChat(
          tester,
          size: size,
          textScale: textScale,
        );
        expect(tester.takeException(), isNull, reason: 'Before starting call');
        final start = tester.getRect(find.byKey(const Key('realtime-start')));
        expect(start.height, greaterThanOrEqualTo(48));
        expect(start.bottom, lessThanOrEqualTo(size.height));
        await _startCall(tester);
        expect(tester.takeException(), isNull, reason: 'While connecting');
        for (final status in ['listening', 'speaking', 'thinking']) {
          fixture.voice.emit({'type': 'status', 'status': status});
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'Status: $status');
          final end = tester.getRect(find.byKey(const Key('realtime-end')));
          final mute = tester.getRect(find.byTooltip('Tắt micro'));
          expect(end.height, greaterThanOrEqualTo(48));
          expect(mute.height, greaterThanOrEqualTo(48));
          for (final control in [end, mute]) {
            expect(control.left, greaterThanOrEqualTo(0));
            expect(control.right, lessThanOrEqualTo(size.width));
            expect(control.bottom, lessThanOrEqualTo(size.height));
          }
        }
        await tester.tap(find.byTooltip('Tắt micro'));
        await tester.pump();
        expect(find.text('Micro đang tắt'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'While muted');
        await tester.tap(find.byKey(const Key('realtime-end')));
        await tester.pump();
        expect(find.byKey(const Key('realtime-start')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'After ending call');
        expect(fixture.restRequests, 0);
        await _unmount(tester);
      },
    );
  }
}
