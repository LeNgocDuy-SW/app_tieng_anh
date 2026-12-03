import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_stats.dart';
import '../services/auth_service.dart';

class UserStatsNotifier extends Notifier<UserStats> {
  static const String _keyStreak = 'stats_streak';
  static const String _keyGems = 'stats_gems';
  static const String _keyXp = 'stats_xp';
  static const String _keyCompletedIds = 'stats_completed_ids';
  static const String _keyActiveId = 'stats_active_id';
  static const String _keyHearts = 'stats_hearts';
  Future<void> _roleplayRewardQueue = Future.value();

  int _mutationVersion = 0;

  @override
  UserStats build() {
    reloadForCurrentUser(fromBuild: true);
    return const UserStats();
  }

  Future<String> _scopedKey(String base) async {
    final prefix = await AuthService.getUserStoragePrefix();
    return '$prefix$base';
  }

  Future<void> reloadForCurrentUser({bool fromBuild = false}) async {
    final targetVersion = fromBuild ? _mutationVersion : ++_mutationVersion;
    try {
      final prefs = await SharedPreferences.getInstance();
      final kStreak = await _scopedKey(_keyStreak);
      final kGems = await _scopedKey(_keyGems);
      final kXp = await _scopedKey(_keyXp);
      final kCompleted = await _scopedKey(_keyCompletedIds);
      final kActive = await _scopedKey(_keyActiveId);

      // Ignore stale load if a newer state mutation or explicit reload happened
      if (_mutationVersion != targetVersion) return;

      final streak = prefs.getInt(kStreak);
      final gems = prefs.getInt(kGems);
      final xp = prefs.getInt(kXp);
      final completedList = prefs.getStringList(kCompleted);
      final activeId = prefs.getString(kActive);
      final hearts = prefs.getInt(await _scopedKey(_keyHearts));
      if (_mutationVersion != targetVersion) return;

      if (streak != null ||
          gems != null ||
          completedList != null ||
          activeId != null) {
        state = UserStats(
          streak: streak ?? 14,
          gems: gems ?? 450,
          totalXp: xp ?? 1250,
          completedLessonIds: completedList != null
              ? completedList.toSet()
              : const {},
          activeLessonId: activeId ?? 'L1',
          hearts: hearts ?? 5,
        );
      } else {
        // Fresh user: clean initial stats
        state = const UserStats();
      }
    } catch (_) {}
  }

  Future<void> _saveToPrefs() async {
    final snapshot = state;
    final saveVersion = _mutationVersion;
    try {
      final prefix = await AuthService.getUserStoragePrefix();
      if (_mutationVersion != saveVersion) return;
      final prefs = await SharedPreferences.getInstance();
      if (_mutationVersion != saveVersion) return;
      await prefs.setInt('$prefix$_keyStreak', snapshot.streak);
      await prefs.setInt('$prefix$_keyGems', snapshot.gems);
      await prefs.setInt('$prefix$_keyXp', snapshot.totalXp);
      await prefs.setInt('$prefix$_keyHearts', snapshot.hearts);
      await prefs.setStringList(
        '$prefix$_keyCompletedIds',
        snapshot.completedLessonIds.toList(),
      );
      await prefs.setString(
        '$prefix$_keyActiveId',
        snapshot.activeLessonId,
      );
    } catch (_) {}
  }

  void addGems(int amount) {
    _mutationVersion++;
    state = state.copyWith(gems: state.gems + amount);
    _saveToPrefs();
  }

  void addXp(int amount) {
    _mutationVersion++;
    state = state.copyWith(totalXp: state.totalXp + amount);
    _saveToPrefs();
  }

  /// A mission can award progress only once, including after reopening the app.
  Future<bool> claimRoleplayReward(
    String missionId, {
    int gemsEarned = 20,
    int xpEarned = 25,
  }) {
    final claim = _roleplayRewardQueue.then((_) async {
      final prefix = await AuthService.getUserStoragePrefix();
      final prefs = await SharedPreferences.getInstance();
      final key = '${prefix}stats_roleplay_claims';
      final claims = prefs.getStringList(key)?.toSet() ?? <String>{};
      if (missionId.isEmpty || claims.contains(missionId)) return false;
      claims.add(missionId);
      await prefs.setStringList(key, claims.toList());
      if (prefix != await AuthService.getUserStoragePrefix()) return false;
      _mutationVersion++;
      state = state.copyWith(
        gems: state.gems + gemsEarned,
        totalXp: state.totalXp + xpEarned,
      );
      await _saveToPrefs();
      return true;
    });
    _roleplayRewardQueue = claim.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return claim;
  }

  void incrementStreak() {
    _mutationVersion++;
    state = state.copyWith(streak: state.streak + 1);
    _saveToPrefs();
  }

  Future<void> completeLesson(
    String lessonId, {
    String? nextLessonId,
    int gemsEarned = 20,
    int xpEarned = 15,
  }) async {
    _mutationVersion++;
    final updatedCompleted = Set<String>.from(state.completedLessonIds)
      ..add(lessonId);

    String nextLesson = nextLessonId ?? state.activeLessonId;
    if (nextLessonId == null) {
      final match = RegExp(r'^L(\d+)$').firstMatch(lessonId);
      if (match != null) {
        final num = int.tryParse(match.group(1)!) ?? 0;
        nextLesson = 'L${num + 1}';
      }
    }

    state = state.copyWith(
      gems: state.gems + gemsEarned,
      totalXp: state.totalXp + xpEarned,
      completedLessonIds: updatedCompleted,
      activeLessonId: nextLesson,
    );
    await _saveToPrefs();
  }

  Future<void> syncState({
    required Set<String> completedIds,
    required String activeId,
  }) async {
    _mutationVersion++;
    state = state.copyWith(
      completedLessonIds: completedIds,
      activeLessonId: activeId,
    );
    await _saveToPrefs();
  }

  void resetProgress() {
    _mutationVersion++;
    state = const UserStats();
    _saveToPrefs();
  }

  void loseHeart() {
    if (state.hearts > 0) {
      _mutationVersion++;
      state = state.copyWith(hearts: state.hearts - 1);
      _saveToPrefs();
    }
  }

  void refillHearts() {
    _mutationVersion++;
    state = state.copyWith(hearts: state.maxHearts);
    _saveToPrefs();
  }
}

final userStatsProvider = NotifierProvider<UserStatsNotifier, UserStats>(() {
  return UserStatsNotifier();
});
