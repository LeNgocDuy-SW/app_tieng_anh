class WordScore {
  final String word;
  final int score; // 0 - 100
  final String status; // 'green', 'yellow', 'red'
  final String ipa;
  final String? tip;

  WordScore({
    required this.word,
    required this.score,
    required this.status,
    required this.ipa,
    this.tip,
  });

  factory WordScore.fromJson(Map<String, dynamic> json) {
    return WordScore(
      word: json['word'] as String? ?? '',
      score: (json['score'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'green',
      ipa: json['ipa'] as String? ?? '',
      tip: json['tip'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'word': word,
    'score': score,
    'status': status,
    'ipa': ipa,
    'tip': tip,
  };
}

class PronunciationResult {
  final String targetSentence;
  final int overallScore;
  final int cadenceWpm;
  final String mainTip;
  final List<WordScore> words;

  PronunciationResult({
    required this.targetSentence,
    required this.overallScore,
    this.cadenceWpm = 92,
    required this.mainTip,
    required this.words,
  });

  factory PronunciationResult.fromJson(Map<String, dynamic> json) {
    return PronunciationResult(
      targetSentence: json['target_sentence'] as String? ?? '',
      overallScore: (json['overall_score'] as num?)?.toInt() ?? 80,
      cadenceWpm: (json['cadence_wpm'] as num?)?.toInt() ?? 92,
      mainTip: json['main_tip'] as String? ?? 'Keep up the good pronunciation!',
      words: (json['words'] as List<dynamic>?)
              ?.map((e) => WordScore.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}

