import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/models/curriculum_model.dart';
import 'package:capylingo/models/vocab_word.dart';
import 'package:capylingo/providers/curriculum_provider.dart';
import 'package:capylingo/providers/vocabulary_provider.dart';
import 'package:capylingo/services/spaced_repetition_service.dart';

class _NoCurriculum extends CurriculumNotifier {
  @override
  CurriculumModel? build() => null;
}

VocabWord _word({String id = 'test_word', String word = 'Recall'}) => VocabWord(
  id: id,
  word: word,
  partOfSpeech: 'verb',
  ipa: '/rɪˈkɔːl/',
  meaning: 'Nhớ lại',
  exampleSentence: 'I can recall this word.',
  exampleTranslation: 'Tôi có thể nhớ từ này.',
);

ProviderContainer _container() => ProviderContainer(
  overrides: [curriculumProvider.overrideWith(_NoCurriculum.new)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'auth_is_logged_in': true,
      'auth_current_username': 'alice',
    }),
  );

  test(
    'Recall grows interval; a lapse keeps history and returns in ten minutes',
    () {
      final now = DateTime(2030, 2, 3, 10);
      final first = SpacedRepetitionService.review(_word(), 'Good', now: now);
      final second = SpacedRepetitionService.review(
        first,
        'Good',
        now: first.nextReviewDate,
      );
      expect(first.intervalDays, 1);
      expect(second.intervalDays, greaterThan(first.intervalDays));
      final lapse = SpacedRepetitionService.review(
        second,
        'Again',
        now: second.nextReviewDate,
      );
      expect(
        lapse.nextReviewDate.difference(second.nextReviewDate),
        const Duration(minutes: 10),
      );
      expect(lapse.reviewCount, 3);
      expect(lapse.lapseCount, 1);
      expect(lapse.easeFactor, lessThan(second.easeFactor));
      expect(
        SpacedRepetitionService.review(
          lapse,
          'Good',
          now: lapse.nextReviewDate,
        ).intervalDays,
        1,
      );
    },
  );

  test('Scheduling handles hard/easy and caps long-term intervals', () {
    final now = DateTime(2030);
    expect(
      SpacedRepetitionService.review(_word(), 'Hard', now: now).intervalDays,
      1,
    );
    expect(
      SpacedRepetitionService.review(_word(), 'Easy', now: now).intervalDays,
      4,
    );
    final mastered = _word().copyWith(
      reviewCount: 12,
      intervalDays: 300,
      easeFactor: 3,
    );
    final next = SpacedRepetitionService.review(mastered, 'Easy', now: now);
    expect(next.intervalDays, 365);
    expect(next.easeFactor, 3);
    expect(
      () => SpacedRepetitionService.review(mastered, 'unsupported'),
      throwsArgumentError,
    );
  });

  test(
    'All schedule state survives JSON roundtrip and old word payloads migrate',
    () {
      final scheduled = SpacedRepetitionService.review(
        _word(),
        'Again',
        now: DateTime(2030),
      );
      final restored = VocabWord.fromJson(
        jsonDecode(jsonEncode(scheduled.toJson())) as Map<String, dynamic>,
      );
      expect(restored.nextReviewDate, scheduled.nextReviewDate);
      expect(restored.lastReviewedAt, scheduled.lastReviewedAt);
      expect(restored.reviewCount, 1);
      expect(restored.lapseCount, 1);
      expect(restored.easeFactor, scheduled.easeFactor);
      final legacy = VocabWord.fromJson({'id': 'old', 'word': 'Legacy'});
      expect(legacy.reviewCount, 0);
      expect(legacy.nextReviewDate.isAfter(DateTime.now()), isFalse);
    },
  );

  test(
    'Due queue includes exact boundary and orders overdue before future cards',
    () {
      final now = DateTime(2030);
      final overdue = _word(
        id: 'overdue',
      ).copyWith(nextReviewDate: now.subtract(const Duration(days: 3)));
      final due = _word(id: 'due').copyWith(nextReviewDate: now);
      final future = _word(
        id: 'future',
      ).copyWith(nextReviewDate: now.add(const Duration(seconds: 1)));
      final state = VocabularyState(words: [future, due, overdue]);
      expect(state.dueAt(now).map((w) => w.id), ['overdue', 'due']);
    },
  );

  test(
    'Review persistence, curriculum sync and account switch preserve only own schedule',
    () async {
      var container = _container();
      var notifier = container.read(vocabularyProvider.notifier);
      await notifier.reloadForCurrentUser();
      final id = container.read(vocabularyProvider).words.first.id;
      final at = DateTime(2030, 4, 1);
      expect(await notifier.reviewWord(id, 'Easy', now: at), isTrue);
      final scheduled = container.read(vocabularyProvider).words.first;
      expect(scheduled.reviewCount, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('u_alice_vocab_review_schedule_v1'), isNotNull);
      container.dispose();

      container = _container();
      addTearDown(container.dispose);
      notifier = container.read(vocabularyProvider.notifier);
      await notifier.reloadForCurrentUser();
      var restored = container.read(vocabularyProvider).words.first;
      expect(restored.nextReviewDate, scheduled.nextReviewDate);
      expect(restored.reviewCount, 1);
      final curriculum = CurriculumModel(
        curriculumTitle: 'Test',
        userGoal: 'Practice',
        level: 'A2',
        dailyMinutes: 10,
        units: [
          CurriculumUnit(
            id: 'u',
            unitNumber: 1,
            title: 'Unit',
            description: '',
            nodes: [
              CurriculumNode(
                id: 'lesson',
                title: 'Lesson',
                vocabList: [restored.copyWith(id: 'new_id')],
              ),
            ],
          ),
        ],
      );
      notifier.syncFromCurriculum(curriculum);
      restored = container.read(vocabularyProvider).words.single;
      expect(restored.id, 'new_id');
      expect(restored.reviewCount, 1);
      expect(restored.lastReviewedAt, at);

      await prefs.setString('auth_current_username', 'bob');
      await notifier.reloadForCurrentUser();
      expect(
        container
            .read(vocabularyProvider)
            .words
            .every((w) => w.reviewCount == 0),
        isTrue,
      );
      expect(
        await notifier.reviewWord(
          container.read(vocabularyProvider).words.first.id,
          'Hard',
          now: at,
        ),
        isTrue,
      );
      expect(prefs.getString('u_bob_vocab_review_schedule_v1'), isNotNull);
      await prefs.setString('auth_current_username', 'alice');
      await notifier.reloadForCurrentUser();
      expect(container.read(vocabularyProvider).words.first.reviewCount, 1);
      expect(
        container.read(vocabularyProvider).words.first.nextReviewDate,
        scheduled.nextReviewDate,
      );
    },
  );

  test(
    'A queued old-account review cannot write into the next account',
    () async {
      final container = _container();
      addTearDown(container.dispose);
      final notifier = container.read(vocabularyProvider.notifier);
      await notifier.reloadForCurrentUser();
      final pending = notifier.reviewWord(
        container.read(vocabularyProvider).words.first.id,
        'Easy',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_current_username', 'bob');
      await notifier.reloadForCurrentUser();
      expect(await pending, isFalse);
      expect(prefs.getString('u_bob_vocab_review_schedule_v1'), isNull);
      expect(
        container
            .read(vocabularyProvider)
            .words
            .every((word) => word.reviewCount == 0),
        isTrue,
      );
    },
  );

  test('Concurrent reviews serialize so no schedule entry is lost', () async {
    final container = _container();
    addTearDown(container.dispose);
    final notifier = container.read(vocabularyProvider.notifier);
    await notifier.reloadForCurrentUser();
    final ids = container
        .read(vocabularyProvider)
        .words
        .take(2)
        .map((word) => word.id)
        .toList();
    expect(
      await Future.wait([
        notifier.reviewWord(ids[0], 'Good'),
        notifier.reviewWord(ids[1], 'Easy'),
      ]),
      [true, true],
    );
    await notifier.reloadForCurrentUser();
    expect(
      container
          .read(vocabularyProvider)
          .words
          .take(2)
          .map((word) => word.reviewCount),
      [1, 1],
    );
  });
}
