String practiceDay(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String normalizePracticeAnswer(String text) => text
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r"[^a-z0-9'\s]"), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class LearningMistake {
  final String id;
  final String source;
  final String original;
  final String corrected;
  final String explanation;
  final DateTime createdAt;
  final DateTime nextReviewAt;
  final int successfulReviews;
  final int attempts;

  const LearningMistake({
    required this.id,
    required this.source,
    required this.original,
    required this.corrected,
    required this.explanation,
    required this.createdAt,
    required this.nextReviewAt,
    this.successfulReviews = 0,
    this.attempts = 0,
  });

  bool get isResolved => successfulReviews >= 2;
  bool isDue(DateTime now) => !isResolved && !nextReviewAt.isAfter(now);

  LearningMistake reviewed(bool correct, DateTime now) => LearningMistake(
    id: id, source: source, original: original, corrected: corrected,
    explanation: explanation, createdAt: createdAt,
    nextReviewAt: correct ? now.add(const Duration(days: 1)) : now,
    successfulReviews: correct ? successfulReviews + 1 : 0,
    attempts: attempts + 1,
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'source': source, 'original': original, 'corrected': corrected,
    'explanation': explanation, 'createdAt': createdAt.toIso8601String(),
    'nextReviewAt': nextReviewAt.toIso8601String(),
    'successfulReviews': successfulReviews, 'attempts': attempts,
  };

  factory LearningMistake.fromJson(Map<String, dynamic> json) => LearningMistake(
    id: json['id'] as String, source: json['source'] as String,
    original: json['original'] as String, corrected: json['corrected'] as String,
    explanation: json['explanation'] as String? ?? '',
    createdAt: DateTime.parse(json['createdAt'] as String),
    nextReviewAt: DateTime.parse(json['nextReviewAt'] as String),
    successfulReviews: (json['successfulReviews'] as num?)?.toInt() ?? 0,
    attempts: (json['attempts'] as num?)?.toInt() ?? 0,
  );
}

class PracticeActivity {
  final String kind;
  final String sourceId;
  final DateTime completedAt;
  final int score;
  final int itemCount;
  const PracticeActivity({required this.kind, required this.sourceId,
    required this.completedAt, this.score = 100, this.itemCount = 1});
  Map<String, dynamic> toJson() => {
    'kind': kind, 'sourceId': sourceId,
    'completedAt': completedAt.toIso8601String(), 'score': score,
    'itemCount': itemCount,
  };
  factory PracticeActivity.fromJson(Map<String, dynamic> json) => PracticeActivity(
    kind: json['kind'] as String, sourceId: json['sourceId'] as String,
    completedAt: DateTime.parse(json['completedAt'] as String),
    score: (json['score'] as num?)?.toInt() ?? 100,
    itemCount: (json['itemCount'] as num?)?.toInt() ?? 1,
  );
}

class SkillAssessment {
  final String id;
  final DateTime completedAt;
  final bool isWeekly;
  final int vocabularyScore;
  final int listeningScore;
  final int speakingScore;
  const SkillAssessment({required this.id, required this.completedAt,
    required this.isWeekly, required this.vocabularyScore,
    required this.listeningScore, required this.speakingScore});
  int get overallScore => ((vocabularyScore + listeningScore + speakingScore) / 3).round();
  String get level => overallScore >= 85 ? 'B2' : overallScore >= 65 ? 'B1' : overallScore >= 40 ? 'A2' : 'A1';
  String get weakestSkill {
    final scores = {'Từ vựng': vocabularyScore, 'Nghe': listeningScore, 'Nói': speakingScore};
    return scores.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }
  Map<String, dynamic> toJson() => {
    'id': id, 'completedAt': completedAt.toIso8601String(), 'isWeekly': isWeekly,
    'vocabularyScore': vocabularyScore, 'listeningScore': listeningScore,
    'speakingScore': speakingScore,
  };
  factory SkillAssessment.fromJson(Map<String, dynamic> json) => SkillAssessment(
    id: json['id'] as String, completedAt: DateTime.parse(json['completedAt'] as String),
    isWeekly: json['isWeekly'] as bool? ?? false,
    vocabularyScore: ((json['vocabularyScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
    listeningScore: ((json['listeningScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
    speakingScore: ((json['speakingScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
  );
}

class DailyPracticePlan {
  final String day;
  final List<String> wordIds;
  final String? mistakeId;
  final bool rewardClaimed;
  const DailyPracticePlan({required this.day, required this.wordIds,
    this.mistakeId, this.rewardClaimed = false});
  DailyPracticePlan claimed() => DailyPracticePlan(day: day, wordIds: wordIds,
    mistakeId: mistakeId, rewardClaimed: true);
  Map<String, dynamic> toJson() => {'day': day, 'wordIds': wordIds,
    'mistakeId': mistakeId, 'rewardClaimed': rewardClaimed};
  factory DailyPracticePlan.fromJson(Map<String, dynamic> json) => DailyPracticePlan(
    day: json['day'] as String,
    wordIds: (json['wordIds'] as List).cast<String>(),
    mistakeId: json['mistakeId'] as String?,
    rewardClaimed: json['rewardClaimed'] as bool? ?? false,
  );
}

class LearningProgressState {
  final bool isLoading;
  final String? error;
  final List<LearningMistake> mistakes;
  final List<PracticeActivity> activities;
  final List<SkillAssessment> assessments;
  final DailyPracticePlan? dailyPlan;
  const LearningProgressState({this.isLoading = false, this.error,
    this.mistakes = const [], this.activities = const [],
    this.assessments = const [], this.dailyPlan});
  SkillAssessment? get latestAssessment => assessments.isEmpty ? null : assessments.last;
  String get recommendedLevel => latestAssessment?.level ?? 'A2';
  List<LearningMistake> get dueMistakes => mistakes.where((m) => m.isDue(DateTime.now())).toList();
  List<PracticeActivity> activitiesOn(String day) => activities.where((a) => practiceDay(a.completedAt) == day).toList();
  Set<String> doneIds(String kind, String day) => activitiesOn(day)
      .where((a) => a.kind == kind).map((a) => a.sourceId).toSet();
  int dailyStepsCompleted(DailyPracticePlan plan) {
    final reviewed = doneIds('review', plan.day);
    final reviewDone = plan.wordIds.every(reviewed.contains);
    final correctionDone = plan.mistakeId != null
        ? doneIds('mistake', plan.day).contains(plan.mistakeId)
        : doneIds('listening', plan.day).isNotEmpty;
    final challengeDone = doneIds('challenge', plan.day).isNotEmpty;
    return [reviewDone, correctionDone, challengeDone].where((done) => done).length;
  }
  LearningProgressState copyWith({bool? isLoading, String? error,
    List<LearningMistake>? mistakes, List<PracticeActivity>? activities,
    List<SkillAssessment>? assessments, DailyPracticePlan? dailyPlan}) => LearningProgressState(
      isLoading: isLoading ?? this.isLoading, error: error,
      mistakes: mistakes ?? this.mistakes, activities: activities ?? this.activities,
      assessments: assessments ?? this.assessments, dailyPlan: dailyPlan ?? this.dailyPlan,
    );
}
