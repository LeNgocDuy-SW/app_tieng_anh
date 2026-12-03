class VocabWord {
  final String id;
  final String word;
  final String partOfSpeech;
  final String ipa;
  final String meaning;
  final String exampleSentence;
  final String exampleTranslation;
  final String difficultyLevel;
  final int intervalDays;
  final DateTime nextReviewDate;
  final bool isSaved;
  final int reviewCount;
  final int lapseCount;
  final double easeFactor;
  final DateTime? lastReviewedAt;

  VocabWord({
    required this.id,
    required this.word,
    required this.partOfSpeech,
    required this.ipa,
    required this.meaning,
    required this.exampleSentence,
    required this.exampleTranslation,
    this.difficultyLevel = 'Good',
    this.intervalDays = 1,
    DateTime? nextReviewDate,
    this.isSaved = true,
    this.reviewCount = 0,
    this.lapseCount = 0,
    this.easeFactor = 2.5,
    this.lastReviewedAt,
  }) : nextReviewDate = nextReviewDate ?? DateTime.now();

  VocabWord copyWith({
    String? id,
    String? word,
    String? partOfSpeech,
    String? ipa,
    String? meaning,
    String? exampleSentence,
    String? exampleTranslation,
    String? difficultyLevel,
    int? intervalDays,
    DateTime? nextReviewDate,
    bool? isSaved,
    int? reviewCount,
    int? lapseCount,
    double? easeFactor,
    DateTime? lastReviewedAt,
  }) {
    return VocabWord(
      id: id ?? this.id,
      word: word ?? this.word,
      partOfSpeech: partOfSpeech ?? this.partOfSpeech,
      ipa: ipa ?? this.ipa,
      meaning: meaning ?? this.meaning,
      exampleSentence: exampleSentence ?? this.exampleSentence,
      exampleTranslation: exampleTranslation ?? this.exampleTranslation,
      difficultyLevel: difficultyLevel ?? this.difficultyLevel,
      intervalDays: intervalDays ?? this.intervalDays,
      nextReviewDate: nextReviewDate ?? this.nextReviewDate,
      isSaved: isSaved ?? this.isSaved,
      reviewCount: reviewCount ?? this.reviewCount,
      lapseCount: lapseCount ?? this.lapseCount,
      easeFactor: easeFactor ?? this.easeFactor,
      lastReviewedAt: lastReviewedAt ?? this.lastReviewedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'word': word,
    'part_of_speech': partOfSpeech,
    'ipa': ipa,
    'meaning': meaning,
    'example_sentence': exampleSentence,
    'example_translation': exampleTranslation,
    'difficulty_level': difficultyLevel,
    'interval_days': intervalDays,
    'next_review_date': nextReviewDate.toIso8601String(),
    'is_saved': isSaved,
    'review_count': reviewCount,
    'lapse_count': lapseCount,
    'ease_factor': easeFactor,
    'last_reviewed_at': lastReviewedAt?.toIso8601String(),
  };

  factory VocabWord.fromJson(Map<String, dynamic> json) {
    return VocabWord(
      id: (json['id'] ?? '').toString(),
      word: (json['word'] ?? '').toString(),
      partOfSpeech: (json['part_of_speech'] ?? 'noun').toString(),
      ipa: (json['ipa'] ?? '/.../').toString(),
      meaning: (json['meaning'] ?? '').toString(),
      exampleSentence: (json['example_sentence'] ?? '').toString(),
      exampleTranslation: (json['example_translation'] ?? '').toString(),
      difficultyLevel: (json['difficulty_level'] ?? 'Good').toString(),
      intervalDays: ((json['interval_days'] as num?)?.toInt() ?? 1).clamp(
        0,
        365,
      ),
      nextReviewDate: DateTime.tryParse('${json['next_review_date'] ?? ''}'),
      isSaved: json['is_saved'] as bool? ?? true,
      reviewCount: ((json['review_count'] as num?)?.toInt() ?? 0).clamp(
        0,
        1000000,
      ),
      lapseCount: ((json['lapse_count'] as num?)?.toInt() ?? 0).clamp(
        0,
        1000000,
      ),
      easeFactor: ((json['ease_factor'] as num?)?.toDouble() ?? 2.5).clamp(
        1.3,
        3.0,
      ),
      lastReviewedAt: DateTime.tryParse('${json['last_reviewed_at'] ?? ''}'),
    );
  }
}
