import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/providers/learning_progress_provider.dart';
import 'package:capylingo/screens/practice/listening_screen.dart';
import 'package:capylingo/screens/practice/assessment_screen.dart';
import 'package:capylingo/services/practice_content.dart';

Future<ProviderContainer> mountPractice(
  WidgetTester tester,
  Widget screen,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> tapText(WidgetTester tester, String label) async {
  final finder = find.text(label);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_tts'),
          (call) async => 1,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), null);
  });
  testWidgets(
    'Revealing all answers does not fabricate a completed listening session',
    (tester) async {
      final container = await mountPractice(tester, const ListeningScreen());
      await tapText(tester, 'Bắt đầu nghe');
      for (var i = 0; i < 3; i++) {
        await tapText(tester, 'Xem câu mẫu · Không tính điểm');
        await tapText(
          tester,
          i == 2 ? 'Xem kết quả lượt nghe' : 'Nghe câu tiếp theo',
        );
      }
      expect(find.text('Đã kết thúc lượt nghe'), findsOneWidget);
      expect(container.read(learningProgressProvider).activities, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'A real typed listening session saves actual score and mistakes',
    (tester) async {
      final container = await mountPractice(tester, const ListeningScreen());
      await tapText(tester, 'Bắt đầu nghe');
      final passage = PracticeContent.passageFor('A2');
      for (var i = 0; i < 3; i++) {
        await tapText(tester, 'Nghe câu');
        await tester.enterText(
          find.byType(TextField),
          i == 0 ? 'a wrong answer' : passage.sentences[i],
        );
        await tester.pump();
        await tapText(tester, 'Kiểm tra câu trả lời');
        await tapText(
          tester,
          i == 2 ? 'Xem kết quả lượt nghe' : 'Nghe câu tiếp theo',
        );
      }
      final progress = container.read(learningProgressProvider);
      expect(progress.activities.length, 1);
      expect(progress.activities.single.kind, 'listening');
      expect(progress.activities.single.score, lessThan(100));
      expect(progress.activities.single.score, greaterThan(0));
      expect(progress.mistakes.length, 1);
      expect(progress.mistakes.single.original, 'a wrong answer');
      expect(progress.mistakes.single.corrected, passage.sentences.first);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Skipping unmeasured listening and speech only gives partial assessment',
    (tester) async {
      final container = await mountPractice(tester, const AssessmentScreen());
      await tapText(tester, 'Bắt đầu đánh giá');
      for (final question in PracticeContent.vocabularyForms.first) {
        await tapText(tester, question.options[question.answer]);
        await tapText(tester, 'Kiểm tra đáp án');
        await tapText(tester, 'Câu tiếp theo');
      }
      for (var i = 0; i < 3; i++) {
        await tapText(tester, 'Không nghe được · Bỏ qua không tính điểm');
        await tapText(tester, 'Tiếp tục bài đánh giá');
      }
      await tapText(tester, 'Xem kết quả từng phần · Chưa lưu mức độ');
      expect(find.text('Kết quả từng phần'), findsOneWidget);
      expect(container.read(learningProgressProvider).assessments, isEmpty);
      expect(container.read(learningProgressProvider).activities, isEmpty);
      expect(find.text('Làm lại phần nghe'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
