class GrammarFeedback {
  final bool hasError;
  final String correctedSentence;
  final String explanation;
  final int grammarScore;

  GrammarFeedback({
    required this.hasError,
    required this.correctedSentence,
    required this.explanation,
    required this.grammarScore,
  });

  factory GrammarFeedback.fromJson(Map<String, dynamic> json) {
    return GrammarFeedback(
      hasError: json['has_error'] as bool? ?? false,
      correctedSentence: json['corrected_sentence'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
      grammarScore: (json['grammar_score'] as num?)?.toInt() ?? 85,
    );
  }
}

class ChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final String? audioDuration;
  final bool isSpoken;
  final GrammarFeedback? grammarFeedback;
  final List<String> matchedMissionWords;

  ChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    DateTime? timestamp,
    this.audioDuration,
    this.isSpoken = false,
    this.grammarFeedback,
    this.matchedMissionWords = const [],
  }) : timestamp = timestamp ?? DateTime.now();
}

