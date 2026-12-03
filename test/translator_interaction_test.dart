import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/core/widgets/duo_button.dart';
import 'package:capylingo/providers/vocabulary_provider.dart';
import 'package:capylingo/screens/translator/translator_screen.dart';

class _EmptyVocabularyNotifier extends VocabularyNotifier {
  @override
  VocabularyState build() => VocabularyState(words: []);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> showTranslator(
    WidgetTester tester, {
    ProviderContainer? container,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final providerContainer = container ?? ProviderContainer();
    if (container == null) addTearDown(providerContainer.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: providerContainer,
        child: MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: const TranslatorScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Typing and clearing update count and empty-submit state', (
    tester,
  ) async {
    await showTranslator(tester);
    final input = find.byKey(const Key('translator-input'));
    final submit = find.byKey(const Key('translator-submit'));
    await tester.enterText(input, 'Xin chào');
    await tester.pump();
    expect(find.text('8/1000 ký tự'), findsOneWidget);
    expect(tester.widget<DuoButton>(submit).onPressed, isNotNull);
    await tester.enterText(input, '   ');
    await tester.pump();
    expect(tester.widget<DuoButton>(submit).onPressed, isNull);
    await tester.tap(find.byKey(const Key('translator-clear')));
    await tester.pump();
    expect(find.text('0/1000 ký tự'), findsOneWidget);
    expect(tester.widget<DuoButton>(submit).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Swap reverses direction and reuses the actual translated text', (
    tester,
  ) async {
    await showTranslator(tester);
    await tester.tap(find.byKey(const Key('translator-swap')));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(
      find.byKey(const Key('translator-input')),
    );
    expect(input.controller!.text, "I'd like to book a table for two tonight.");
    expect(input.decoration!.labelText, 'Nội dung tiếng anh');
    expect(find.text('Câu nói của bạn, tự nhiên hơn.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Copy and save use the visible example without invented IPA', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        vocabularyProvider.overrideWith(_EmptyVocabularyNotifier.new),
      ],
    );
    addTearDown(container.dispose);
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await showTranslator(tester, container: container);
    final copy = find.text('Sao chép');
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copiedText, "I'd like to book a table for two tonight.");
    final save = find.text('Lưu để ôn lại');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final saved = container.read(vocabularyProvider).words.single;
    expect(saved.word, 'Book a table');
    expect(saved.meaning, 'Đặt bàn');
    expect(saved.ipa, isEmpty);
    expect(saved.exampleSentence, copiedText);
    expect(find.text('Đã lưu vào kho từ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 640), const Size(844, 390)]) {
    testWidgets('Translation remains usable at $size and enlarged text', (
      tester,
    ) async {
      await showTranslator(tester, size: size, textScale: 1.6);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Lưu để ôn lại'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
