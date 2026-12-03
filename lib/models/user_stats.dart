class UserStats {
  final int streak;
  final int gems;
  final int hearts;
  final int maxHearts;
  final int totalXp;
  final Set<String> completedLessonIds;
  final String activeLessonId;

  const UserStats({
    this.streak = 14,
    this.gems = 450,
    this.hearts = 5,
    this.maxHearts = 5,
    this.totalXp = 1250,
    this.completedLessonIds = const {},
    this.activeLessonId = 'L1',
  });

  UserStats copyWith({
    int? streak,
    int? gems,
    int? hearts,
    int? maxHearts,
    int? totalXp,
    Set<String>? completedLessonIds,
    String? activeLessonId,
  }) {
    return UserStats(
      streak: streak ?? this.streak,
      gems: gems ?? this.gems,
      hearts: hearts ?? this.hearts,
      maxHearts: maxHearts ?? this.maxHearts,
      totalXp: totalXp ?? this.totalXp,
      completedLessonIds: completedLessonIds ?? this.completedLessonIds,
      activeLessonId: activeLessonId ?? this.activeLessonId,
    );
  }
}

