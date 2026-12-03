import 'package:flutter_test/flutter_test.dart';
import 'package:capylingo/services/practice_content.dart';

void main() {
  test(
    'Dictation ignores capitalization and punctuation, preserves contraction',
    () {
      final comparison = PracticeContent.compare(
        "I'd like some tea, please!",
        "i'd like some tea please",
      );
      expect(comparison.isExact, isTrue);
      expect(comparison.score, 100);
    },
  );
  test(
    'Omissions, extra words, and repeated words affect actual word alignment',
    () {
      final missing = PracticeContent.compare(
        'we need to go now',
        'we need go now',
      );
      expect(missing.missing, ['to']);
      expect(missing.score, 80);
      final extra = PracticeContent.compare('I like tea', 'I really like tea');
      expect(extra.extra, ['really']);
      expect(extra.score, 67);
      final repeated = PracticeContent.compare('very very good', 'very good');
      expect(repeated.missing, ['very']);
      expect(repeated.score, lessThan(100));
    },
  );
  test('Word order and long nonsense inputs cannot receive perfect scores', () {
    expect(
      PracticeContent.compare('we can help you', 'you help can we').score,
      lessThan(70),
    );
    expect(
      PracticeContent.compare(
        'tea please',
        'wrong words in a different unrelated sentence',
      ).score,
      0,
    );
    expect(PracticeContent.compare('tea please', '').score, 0);
    expect(PracticeContent.compare('', 'tea please').score, 0);
  });
  test(
    'Every supported difficulty has varied complete three sentence lessons',
    () {
      expect(
        PracticeContent.passages.map((p) => p.id).toSet().length,
        PracticeContent.passages.length,
      );
      for (final level in ['A1', 'A2', 'B1', 'B2']) {
        final first = PracticeContent.passageFor(level);
        final next = PracticeContent.passageFor(level, variant: 1);
        expect(first.level, level);
        expect(first.id, isNot(next.id));
        expect(first.sentences.length, 3);
        expect(first.translations.length, first.sentences.length);
        expect(first.sentences.every((s) => s.trim().isNotEmpty), isTrue);
      }
    },
  );
  test(
    'Assessment forms span all levels and have unambiguous valid answers',
    () {
      for (final form in PracticeContent.vocabularyForms) {
        expect(form.map((q) => q.level).toSet(), {'A1', 'A2', 'B1', 'B2'});
        expect(form.length, 8);
        for (final question in form) {
          expect(
            question.answer,
            inInclusiveRange(0, question.options.length - 1),
          );
          expect(question.options.toSet().length, question.options.length);
        }
      }
      expect(
        PracticeContent.assessmentListening(0),
        isNot(PracticeContent.assessmentListening(1)),
      );
      expect(PracticeContent.assessmentListening(0).length, 3);
      expect(
        PracticeContent.assessmentSpeaking(0),
        isNot(PracticeContent.assessmentSpeaking(1)),
      );
    },
  );
}
