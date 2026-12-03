import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/main.dart';
import 'package:capylingo/core/widgets/duo_button.dart';
import 'package:capylingo/core/widgets/tap_translate_text.dart';
import 'package:capylingo/providers/curriculum_provider.dart';
import 'package:capylingo/providers/user_stats_provider.dart';
import 'package:capylingo/providers/vocabulary_provider.dart';
import 'package:capylingo/services/auth_service.dart';
import 'package:capylingo/services/curriculum_generator_service.dart';
import 'package:capylingo/services/dictionary_service.dart';
import 'package:capylingo/services/speech_service.dart';
import 'package:capylingo/screens/home/home_map_screen.dart';
import 'package:capylingo/screens/pronunciation/pronunciation_lesson_modal.dart';
import 'package:capylingo/screens/vocab/vocab_srs_screen.dart';
import 'package:capylingo/screens/auth/register_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Fresh install flow: WelcomeScreen renders cleanly without overflow on small mobile screen and Get Started navigates to LoginScreen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({
        'is_roadmap_generated': false,
        'auth_is_logged_in': false,
      });

      await tester.pumpWidget(const ProviderScope(child: CapyLingoApp()));

      // Pump entrance animation frames
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));

      // WelcomeScreen is displayed with no overflows
      expect(find.text('capylingo'), findsOneWidget);
      expect(find.text('Bắt đầu hành trình'), findsOneWidget);
      expect(find.text('Mình đã có tài khoản'), findsOneWidget);
      expect(find.text('Thêm một từ.'), findsOneWidget);

      // Press GET STARTED -> First-time user must go to LoginScreen!
      await tester.ensureVisible(find.text('Bắt đầu hành trình'));
      await tester.pump();
      await tester.tap(find.text('Bắt đầu hành trình'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Đăng Nhập'), findsOneWidget);
      expect(find.text('ĐĂNG KÝ NGAY'), findsOneWidget);
    },
  );

  testWidgets(
    'Returning user flow: renders Home Map cleanly with status bar padding and zero overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375 * 2, 720 * 2);
      tester.view.devicePixelRatio = 2.0;
      tester.view.viewPadding = const FakeViewPadding(
        top: 44 * 2,
        bottom: 20 * 2,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewPadding);

      SharedPreferences.setMockInitialValues({
        'is_roadmap_generated': true,
        'auth_is_logged_in': true,
      });

      await tester.pumpWidget(const ProviderScope(child: CapyLingoApp()));

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Directly in Main Navigation with zero overflow errors
      expect(find.text('EN'), findsOneWidget);
      expect(find.text('Hành trình'), findsOneWidget);
      expect(find.text('Từ vựng'), findsOneWidget);
      expect(find.text('Luyện nói'), findsOneWidget);
      expect(find.text('Dịch'), findsOneWidget);
    },
  );

  testWidgets(
    'RegisterScreen validates username, phone, password, confirm password and navigates to Onboarding',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: RegisterScreen())),
      );

      await tester.pump();

      expect(find.text('Đăng Ký Tài Khoản'), findsOneWidget);
      expect(find.text('Tên đăng nhập (Username)'), findsOneWidget);
      expect(find.text('Số điện thoại'), findsOneWidget);
      expect(find.text('Mật khẩu (Password)'), findsOneWidget);
      expect(find.text('Xác nhận mật khẩu'), findsOneWidget);

      // Fill fields with valid values
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'capy_test');
      await tester.enterText(fields.at(1), '0912345678');
      await tester.enterText(fields.at(2), '123456');
      await tester.enterText(fields.at(3), '123456');
      await tester.pump();

      await tester.ensureVisible(find.text('ĐĂNG KÝ & BẮT ĐẦU'));
      await tester.pump();
      await tester.tap(find.text('ĐĂNG KÝ & BẮT ĐẦU'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // After registration on fresh app, navigates to OnboardingSurveyScreen!
      expect(find.text('1/4'), findsOneWidget);
    },
  );

  testWidgets('DuoButton tactile press test', (WidgetTester tester) async {
    bool tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuoButton(
            text: 'TEST BUTTON',
            onPressed: () {
              tapped = true;
            },
          ),
        ),
      ),
    );

    expect(find.text('TEST BUTTON'), findsOneWidget);

    await tester.tap(find.text('TEST BUTTON'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tapped, isTrue);
  });

  test(
    'Sequential lesson progression: L1 -> L2 -> L3 -> L4 -> L5 -> L6 -> check_u1 -> L7 (cross-unit)',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );

      final notifier = container.read(curriculumProvider.notifier);
      notifier.setCurriculum(curriculum);

      expect(container.read(userStatsProvider).activeLessonId, 'L1');

      await notifier.markNodeCompleted('L1');
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L1'),
        isTrue,
      );
      expect(container.read(userStatsProvider).activeLessonId, 'L2');

      await notifier.markNodeCompleted('L2');
      expect(container.read(userStatsProvider).activeLessonId, 'L3');

      await notifier.markNodeCompleted('L3');
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L3'),
        isTrue,
      );
      expect(container.read(userStatsProvider).activeLessonId, 'L4');

      await notifier.markNodeCompleted('L4');
      expect(container.read(userStatsProvider).activeLessonId, 'L5');

      await notifier.markNodeCompleted('L5');
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L5'),
        isTrue,
      );
      expect(container.read(userStatsProvider).activeLessonId, 'L6');

      await notifier.markNodeCompleted('L6');
      expect(container.read(userStatsProvider).activeLessonId, 'check_u1');

      // Completing Unit 1 checkpoint should unlock Unit 2's L7!
      await notifier.markNodeCompleted('check_u1');
      expect(container.read(userStatsProvider).activeLessonId, 'L7');
    },
  );

  test('Every lesson node has unique exercises and non-empty vocab', () {
    final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
      CurriculumGeneratorService.defaultSurvey,
    );

    final sentences = <String>{};
    for (final unit in curriculum.units) {
      for (final node in unit.nodes) {
        if (node.type == 'lesson' || node.type == 'checkpoint') {
          expect(
            node.vocabList.isNotEmpty,
            isTrue,
            reason: '${node.id} should have vocab',
          );
          expect(
            node.pronunciationSentences.isNotEmpty,
            isTrue,
            reason: '${node.id} should have sentences',
          );
          final sentence = node.pronunciationSentences.first.sentence;
          expect(
            sentences.contains(sentence),
            isFalse,
            reason: '${node.id} sentence should be unique',
          );
          sentences.add(sentence);
        }
      }
    }
    expect(sentences.length, greaterThanOrEqualTo(35));
  });

  testWidgets(
    'PronunciationLessonModal displays unique 3-stage exercises per node',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      final l4Node = curriculum.units.first.nodes.firstWhere(
        (n) => n.id == 'L4',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: PronunciationLessonModal(
              lessonId: l4Node.id,
              lessonTitle: l4Node.title,
              node: l4Node,
            ),
          ),
        ),
      );

      await tester.pump();

      // Stage 0: Vocab Quiz for L4 ("Retrospective"), NOT "croissant"
      expect(find.text('Chặng 1/3'), findsOneWidget);
      expect(find.text('Retrospective'), findsOneWidget);
      expect(find.textContaining('croissant'), findsNothing);

      // Select the right meaning and advance to Stage 1 (Sentence Builder)
      final optionFinder = find.text(l4Node.vocabList.first.meaning);
      await tester.ensureVisible(optionFinder);
      await tester.pump();
      await tester.tap(optionFinder);
      await tester.pump();
      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();
      await tester.tap(find.text('TIẾP TỤC →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Chặng 2/3'), findsOneWidget);
      expect(
        find.text('Ghép các từ thành câu tiếng Anh hoàn chỉnh:'),
        findsOneWidget,
      );
    },
  );

  test(
    'Per-user isolation: new account requires survey and returning account restores roadmap & progress',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // 1. User A registers and generates/saves a roadmap + completes L1
      final regA = await AuthService.register(
        username: 'alice_capy',
        phone: '0901111111',
        password: 'password123',
        confirmPassword: 'password123',
      );
      expect(regA.isSuccess, isTrue);

      final curriculumA = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      await CurriculumGeneratorService.saveCurriculumProgress(curriculumA);
      container.read(curriculumProvider.notifier).setCurriculum(curriculumA);
      await container.read(curriculumProvider.notifier).markNodeCompleted('L1');

      expect(await CurriculumGeneratorService.isRoadmapGenerated(), isTrue);
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L1'),
        isTrue,
      );
      expect(container.read(userStatsProvider).activeLessonId, 'L2');

      // 2. Logout and register brand-new User B
      await AuthService.logout();
      final regB = await AuthService.register(
        username: 'bob_capy',
        phone: '0902222222',
        password: 'password123',
        confirmPassword: 'password123',
      );
      expect(regB.isSuccess, isTrue);

      container.read(curriculumProvider.notifier).clearState();
      await container.read(userStatsProvider.notifier).reloadForCurrentUser();
      await container.read(curriculumProvider.notifier).reloadForCurrentUser();

      expect(await CurriculumGeneratorService.isRoadmapGenerated(), isFalse);
      expect(container.read(curriculumProvider), isNull);
      expect(container.read(userStatsProvider).completedLessonIds, isEmpty);
      expect(container.read(userStatsProvider).activeLessonId, 'L1');

      // 3. Log back in as User A -> previously saved progress is restored
      final loginA = await AuthService.login(
        identifier: 'alice_capy',
        password: 'password123',
      );
      expect(loginA.isSuccess, isTrue);

      await container.read(userStatsProvider.notifier).reloadForCurrentUser();
      await container.read(curriculumProvider.notifier).reloadForCurrentUser();

      expect(await CurriculumGeneratorService.isRoadmapGenerated(), isTrue);
      expect(container.read(curriculumProvider), isNotNull);
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L1'),
        isTrue,
      );
      expect(container.read(userStatsProvider).activeLessonId, 'L2');
    },
  );

  test(
    'SpeechService evaluates spoken pronunciation accurately across exact, partial, and empty speech',
    () {
      const target = 'I would like a window seat';

      final perfect = SpeechService.evaluateSpokenSentence(
        targetSentence: target,
        spokenText: 'I would like a window seat',
      );
      expect(perfect.overallScore, 100);
      expect(perfect.words.every((w) => w.status == 'green'), isTrue);

      final partial = SpeechService.evaluateSpokenSentence(
        targetSentence: target,
        spokenText: 'I like window',
      );
      expect(partial.overallScore, greaterThan(0));
      expect(partial.overallScore, lessThan(100));

      final empty = SpeechService.evaluateSpokenSentence(
        targetSentence: target,
        spokenText: '',
      );
      expect(empty.overallScore, 0);
      expect(empty.words.every((w) => w.status == 'red'), isTrue);

      expect(
        SpeechService.isWordSpokenMatch(
          'window seat',
          'Can I have a window seat please',
        ),
        isTrue,
      );
      expect(
        SpeechService.isWordSpokenMatch('passport', 'Can I have a window seat'),
        isFalse,
      );
    },
  );

  testWidgets(
    'Wrong answer re-queues missed question at end of lesson with retry badge',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      final l4Node = curriculum.units.first.nodes.firstWhere(
        (n) => n.id == 'L4',
      );
      final correctMeaning = l4Node.vocabList.first.meaning;

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: PronunciationLessonModal(
              lessonId: l4Node.id,
              lessonTitle: l4Node.title,
              node: l4Node,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Chặng 1/3'), findsOneWidget);
      expect(container.read(userStatsProvider).hearts, 5);

      // Find a wrong option inside the quiz cards (any AnimatedContainer whose Text != correctMeaning)
      final optionContainers = find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byWidgetPredicate(
          (widget) => widget is AnimatedContainer && widget.child is Text,
        ),
      );
      Finder? wrongOptionFinder;
      for (int i = 0; i < optionContainers.evaluate().length; i++) {
        final textWidgets = tester.widgetList<Text>(
          find.descendant(
            of: optionContainers.at(i),
            matching: find.byType(Text),
          ),
        );
        if (textWidgets.isNotEmpty &&
            textWidgets.first.data != correctMeaning) {
          wrongOptionFinder = optionContainers.at(i);
          break;
        }
      }
      expect(wrongOptionFinder, isNotNull);

      await tester.ensureVisible(wrongOptionFinder!);
      await tester.pump();
      await tester.tap(wrongOptionFinder);
      await tester.pump();

      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();

      // Lost 1 heart and queue grew from 3 -> 4
      expect(container.read(userStatsProvider).hearts, 4);
      expect(find.text('Chặng 1/4'), findsOneWidget);

      // Advance Stage 1/4 -> 2/4 (Sentence Builder)
      await tester.tap(find.text('TIẾP TỤC →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Chặng 2/4'), findsOneWidget);

      // Pick first word & check wrongly to verify Sentence Builder also queues or answer right
      final wordsInOrder = l4Node.pronunciationSentences.first.sentence
          .trim()
          .split(RegExp(r'\s+'));
      for (final w in wordsInOrder) {
        final chip = find.descendant(
          of: find.byType(Wrap).last,
          matching: find.text(w),
        );
        if (chip.evaluate().isNotEmpty) {
          await tester.ensureVisible(chip.first);
          await tester.pump();
          await tester.tap(chip.first);
          await tester.pump();
        }
      }
      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();
      await tester.tap(find.text('TIẾP TỤC →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Stage 3/4 (Pronunciation) shows deferred retry button instead of completing early!
      expect(find.text('Chặng 3/4'), findsOneWidget);
      expect(find.text('LÀM LẠI CÂU SAI (1) →'), findsOneWidget);

      await tester.tap(find.text('LÀM LẠI CÂU SAI (1) →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Stage 4/4 is the retried wrong vocab question!
      expect(find.text('Chặng 4/4'), findsOneWidget);
      expect(find.text('🔁 LÀM LẠI CÂU SAI'), findsOneWidget);
      expect(find.text(l4Node.vocabList.first.word), findsOneWidget);
    },
  );

  testWidgets(
    'Running out of hearts blocks passing lesson and shows Out of Hearts sheet',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      final l1Node = curriculum.units.first.nodes.firstWhere(
        (n) => n.id == 'L1',
      );
      final correctMeaning = l1Node.vocabList.first.meaning;

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Leave only 1 heart remaining
      container.read(userStatsProvider.notifier)
        ..loseHeart()
        ..loseHeart()
        ..loseHeart()
        ..loseHeart();
      expect(container.read(userStatsProvider).hearts, 1);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: PronunciationLessonModal(
              lessonId: l1Node.id,
              lessonTitle: l1Node.title,
              node: l1Node,
            ),
          ),
        ),
      );
      await tester.pump();

      // Pick a wrong answer on the last heart
      final optionContainers = find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byWidgetPredicate(
          (widget) => widget is AnimatedContainer && widget.child is Text,
        ),
      );
      Finder? wrongOptionFinder;
      for (int i = 0; i < optionContainers.evaluate().length; i++) {
        final textWidgets = tester.widgetList<Text>(
          find.descendant(
            of: optionContainers.at(i),
            matching: find.byType(Text),
          ),
        );
        if (textWidgets.isNotEmpty &&
            textWidgets.first.data != correctMeaning) {
          wrongOptionFinder = optionContainers.at(i);
          break;
        }
      }
      expect(wrongOptionFinder, isNotNull);

      await tester.ensureVisible(wrongOptionFinder!);
      await tester.pump();
      await tester.tap(wrongOptionFinder);
      await tester.pump();
      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Hearts hit 0 -> Out of Hearts modal appears and L1 is NOT marked completed!
      expect(container.read(userStatsProvider).hearts, 0);
      expect(find.text('Hết Tim Rồi! 💔'), findsOneWidget);
      expect(find.text('QUAY VỀ BẢN ĐỒ (CHƯA QUA BÀI)'), findsOneWidget);
      expect(
        container.read(userStatsProvider).completedLessonIds.contains('L1'),
        isFalse,
      );
    },
  );

  test(
    'DictionaryEntry.fromApiJson parses IPA, audio URL, definition, synonyms, antonyms, and example',
    () {
      final sampleJson = <String, dynamic>{
        'word': 'hello',
        'phonetic': '/həˈləʊ/',
        'phonetics': [
          {'text': '/həˈləʊ/', 'audio': ''},
          {
            'text': '/hɛˈloʊ/',
            'audio':
                '//ssl.gstatic.com/dictionary/static/sounds/20200429/hello--_us_1.mp3',
          },
        ],
        'meanings': [
          {
            'partOfSpeech': 'exclamation',
            'definitions': [
              {
                'definition':
                    'Used as a greeting or to begin a phone conversation.',
                'example': 'hello there, Katie!',
                'synonyms': ['hi', 'greetings'],
                'antonyms': ['goodbye'],
              },
            ],
            'synonyms': ['hey'],
            'antonyms': ['farewell'],
          },
        ],
      };

      final entry = DictionaryEntry.fromApiJson(sampleJson);
      expect(entry.word, 'hello');
      expect(entry.ipa, '/həˈləʊ/');
      expect(
        entry.audioUrl,
        'https://ssl.gstatic.com/dictionary/static/sounds/20200429/hello--_us_1.mp3',
      );
      expect(entry.partOfSpeech, 'exclamation');
      expect(
        entry.definition,
        'Used as a greeting or to begin a phone conversation.',
      );
      expect(entry.example, 'hello there, Katie!');
      expect(entry.synonyms, containsAll(['hi', 'greetings', 'hey']));
      expect(entry.antonyms, containsAll(['goodbye', 'farewell']));
    },
  );

  testWidgets(
    'HomeMapScreen displays arrow-only Jump button on scroll away and hides at active lesson',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375 * 2, 700 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({'is_roadmap_generated': true});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      container.read(curriculumProvider.notifier).setCurriculum(curriculum);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HomeMapScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Initially active lesson L1 is visible near top -> jump button is hidden and no 'Bài 1' label
      expect(find.text('Bài 1'), findsNothing);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      final hiddenJump = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byIcon(Icons.arrow_downward_rounded),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(hiddenJump.opacity, 0.0);

      // Scroll far down past L1
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1400),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Up arrow appears with NO text label
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      expect(find.text('Bài 1'), findsNothing);
      final visibleJump = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byIcon(Icons.arrow_upward_rounded),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(visibleJump.opacity, 1.0);

      // Tap the arrow button to scroll back to active lesson
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 250));

      // Active lesson is back on screen -> jump button hides again automatically
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      final rehiddenJump = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byIcon(Icons.arrow_downward_rounded),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(rehiddenJump.opacity, 0.0);

      // Scroll down a second time -> up-arrow reappears reliably every time!
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1400),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    },
  );

  test(
    'DictionaryService.conciseMeaning & quickTranslateWord return crisp meanings',
    () async {
      SharedPreferences.setMockInitialValues({});
      expect(
        DictionaryService.conciseMeaning(
          'Cà phê (thức uống buổi sáng); quán cà phê',
        ),
        'Cà phê',
      );
      expect(
        DictionaryService.conciseMeaning('Xin chào — Chào hỏi thân thiện'),
        'Xin chào',
      );

      final coffeeVi = await DictionaryService.quickTranslateWord('Coffee!');
      expect(coffeeVi, 'cà phê');
    },
  );

  testWidgets(
    'TapTranslateText opens compact translation dialog when word is tapped',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: TapTranslateText('coffee'))),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(TapTranslateText));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(find.text('cà phê'), findsOneWidget);
    },
  );

  testWidgets(
    'Pronunciation stage shows ungraded words (no premature 86% or word %) before user speaks',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      final l1Node = curriculum.units.first.nodes.firstWhere(
        (n) => n.id == 'L1',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: PronunciationLessonModal(
              lessonId: l1Node.id,
              lessonTitle: l1Node.title,
              node: l1Node,
            ),
          ),
        ),
      );
      await tester.pump();

      // Pass Stage 0 (Vocab Quiz)
      final optionFinder = find.text(
        DictionaryService.conciseMeaning(l1Node.vocabList.first.meaning),
      );
      await tester.ensureVisible(optionFinder);
      await tester.pump();
      await tester.tap(optionFinder);
      await tester.pump();
      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();
      await tester.tap(find.text('TIẾP TỤC →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Pass Stage 1 (Sentence Builder)
      final wordsInOrder = l1Node.pronunciationSentences.first.sentence
          .trim()
          .split(RegExp(r'\s+'));
      for (final w in wordsInOrder) {
        final chip = find.descendant(
          of: find.byType(Wrap).last,
          matching: find.text(w),
        );
        await tester.ensureVisible(chip.first);
        await tester.tap(chip.first);
        await tester.pump();
      }
      await tester.tap(find.text('KIỂM TRA'));
      await tester.pump();
      await tester.tap(find.text('TIẾP TỤC →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Stage 2 (Pronunciation) BEFORE speaking must NOT show fake 86% / 94% / 68% scores
      expect(find.text('Chặng 3/3'), findsOneWidget);
      expect(find.text('Đọc to câu giao tiếp này:'), findsOneWidget);
      expect(find.text('86% Score'), findsNothing);
      expect(find.text('94%'), findsNothing);
      expect(find.text('68%'), findsNothing);
      expect(find.text('Chưa chấm'), findsOneWidget);
      expect(find.text('Chờ đọc'), findsOneWidget);

      // Tapping bottom action before speaking keeps user on Stage 2 and asks them to speak first
      await tester.tap(find.text('BẤM MICRO ĐỂ ĐỌC CÂU TRÊN 🎙️'));
      await tester.pump();
      expect(
        find.text(
          'Hãy bấm Micro ở trên và đọc to câu giao tiếp để AI chấm điểm độ chính xác trước khi hoàn thành nhé!',
        ),
        findsOneWidget,
      );
      expect(find.text('Chặng 3/3'), findsOneWidget);
    },
  );

  test(
    'SpeechService.evaluateWordAccuracy passes near-matches >= 75% and rejects unrelated words',
    () {
      expect(SpeechService.evaluateWordAccuracy('Coffee', 'coffee'), 100);
      expect(
        SpeechService.evaluateWordAccuracy('Coffee', 'koffi'),
        greaterThanOrEqualTo(75),
      );
      expect(
        SpeechService.evaluateWordAccuracy('Tea', 'tee'),
        greaterThanOrEqualTo(75),
      );
      expect(
        SpeechService.isWordSpokenMatch('Boarding pass', 'boarding pas'),
        isTrue,
      );
      expect(
        SpeechService.evaluateWordAccuracy('Coffee', 'banana'),
        lessThan(50),
      );
      expect(SpeechService.isWordSpokenMatch('Coffee', 'banana'), isFalse);
    },
  );

  testWidgets(
    'VocabSrsScreen divides roadmap words into small Phần with varied exercises and generates new packs',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({'is_roadmap_generated': true});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final curriculum = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      container.read(curriculumProvider.notifier).setCurriculum(curriculum);

      final vocabState = container.read(vocabularyProvider);
      final syncedCount = vocabState.words.length;
      final packCount = vocabState.packCount;
      expect(syncedCount, greaterThan(15));
      expect(packCount, greaterThan(3));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: VocabSrsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Overview shows finite Phần cards (NOT endless Card 1 of 69) and no Hard/Good/Easy
      expect(find.text('Các Phần ($packCount)'), findsOneWidget);
      expect(find.text('Kho từ ($syncedCount)'), findsOneWidget);
      expect(find.text('Phần 1'), findsOneWidget);
      expect(find.text('Hard'), findsNothing);
      expect(find.text('Good'), findsNothing);
      expect(find.text('Easy'), findsNothing);

      // Start Phần 1 -> Speak step (1/6)
      await tester.tap(find.text('Học ngay').first);
      await tester.pump();
      expect(find.text('1/6'), findsOneWidget);
      expect(find.text('Nói để luyện'), findsOneWidget);

      // Advance to step 2/6 -> EN->VI Quiz
      await tester.ensureVisible(find.text('Từ tiếp theo →'));
      await tester.pump();
      await tester.tap(find.text('Từ tiếp theo →'));
      await tester.pump();
      expect(find.text('2/6'), findsOneWidget);
      expect(find.text('Chọn nghĩa tiếng Việt đúng:'), findsOneWidget);

      // Generating a new batch adds brand-new non-duplicate words
      final added = await container
          .read(vocabularyProvider.notifier)
          .generateAndAppendNewPack();
      expect(added, VocabularyState.packSize);
      expect(
        container.read(vocabularyProvider).words.length,
        syncedCount + VocabularyState.packSize,
      );
      expect(container.read(vocabularyProvider).packCount, packCount + 1);
    },
  );

  test(
    'SpeechService.buildWavBytes creates valid 44-byte RIFF/WAVE PCM header',
    () {
      final pcm = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
      final wav = SpeechService.buildWavBytes(
        pcm,
        sampleRate: 16000,
        channels: 1,
      );
      expect(wav.length, 50);
      // "RIFF" and "WAVE"
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
      expect(wav.sublist(44), [1, 2, 3, 4, 5, 6]);
    },
  );
}
