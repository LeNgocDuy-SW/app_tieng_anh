import 'dart:math' as math;
import '../models/vocab_word.dart';

/// A small, deterministic spaced-review scheduler. Intervals are capped at a
/// year; a lapse returns the card in ten minutes instead of losing its history.
class SpacedRepetitionService {
  static const ratings = ['Again', 'Hard', 'Good', 'Easy'];

  static String normalizeRating(String rating) {
    return ratings.firstWhere(
      (value) => value.toLowerCase() == rating.trim().toLowerCase(),
      orElse: () => throw ArgumentError.value(rating, 'rating'),
    );
  }

  static VocabWord review(VocabWord word, String rating, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final normalized = normalizeRating(rating);
    final first = word.reviewCount == 0 || word.intervalDays == 0;
    var ease = word.easeFactor;
    int days;
    switch (normalized) {
      case 'Again':
        days = 0;
        ease -= .2;
      case 'Hard':
        days = first ? 1 : math.max(1, (word.intervalDays * 1.2).round());
        ease -= .15;
      case 'Good':
        days = first
            ? 1
            : math.max(
                word.intervalDays + 1,
                (word.intervalDays * ease).round(),
              );
      case 'Easy':
        days = first
            ? 4
            : math.max(4, (word.intervalDays * ease * 1.3).round());
        ease += .15;
      default:
        throw StateError('Unsupported review rating');
    }
    days = days.clamp(0, 365);
    return word.copyWith(
      difficultyLevel: normalized,
      intervalDays: days,
      nextReviewDate: at.add(
        normalized == 'Again'
            ? const Duration(minutes: 10)
            : Duration(days: days),
      ),
      lastReviewedAt: at,
      reviewCount: word.reviewCount + 1,
      lapseCount: word.lapseCount + (normalized == 'Again' ? 1 : 0),
      easeFactor: ease.clamp(1.3, 3.0),
    );
  }

  static String intervalLabel(VocabWord word, String rating) {
    final scheduled = review(word, rating);
    if (scheduled.intervalDays == 0) return '10 phút';
    return '${scheduled.intervalDays} ngày';
  }
}
