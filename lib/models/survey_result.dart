class SurveyResult {
  final String learningGoal;
  final String proficiencyLevel;
  final List<String> interests;
  final String dailyCommitment;
  final bool quizAnswerCorrect;

  const SurveyResult({
    required this.learningGoal,
    required this.proficiencyLevel,
    required this.interests,
    required this.dailyCommitment,
    this.quizAnswerCorrect = true,
  });

  Map<String, dynamic> toJson() => {
        'learning_goal': learningGoal,
        'proficiency_level': proficiencyLevel,
        'interests': interests,
        'daily_commitment': dailyCommitment,
        'quiz_answer_correct': quizAnswerCorrect,
      };

  factory SurveyResult.fromJson(Map<String, dynamic> json) {
    return SurveyResult(
      learningGoal: json['learning_goal'] as String? ?? 'Giao tiếp phản xạ',
      proficiencyLevel: json['proficiency_level'] as String? ?? 'B1',
      interests: (json['interests'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? ['Coding & Tech'],
      dailyCommitment: json['daily_commitment'] as String? ?? '15 phút/ngày',
      quizAnswerCorrect: json['quiz_answer_correct'] as bool? ?? true,
    );
  }
}

