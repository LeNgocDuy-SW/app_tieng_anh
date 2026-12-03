import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/learning_progress.dart';
import '../services/auth_service.dart';
import 'user_stats_provider.dart';

class LearningProgressNotifier extends Notifier<LearningProgressState> {
  String? _scope;
  int _epoch = 0;
  bool _disposed = false;
  Future<void>? _loading;
  Future<void> _queue = Future.value();

  @override
  LearningProgressState build() {
    ref.onDispose(() { _disposed = true; _epoch++; });
    _loading = _load(++_epoch);
    return const LearningProgressState(isLoading: true);
  }

  Future<void> reloadForCurrentUser() {
    state = const LearningProgressState(isLoading: true);
    return _loading = _load(++_epoch);
  }

  Future<void> _load(int epoch) async {
    try {
      final scope = await AuthService.getUserStoragePrefix();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('${scope}learning_progress_v1');
      if (_disposed || epoch != _epoch) return;
      _scope = scope;
      if (raw == null) { state = const LearningProgressState(); return; }
      final data = jsonDecode(raw) as Map<String, dynamic>;
      // A bad entry does not discard the rest of a learner's history.
      List<T> decode<T>(String key, T Function(Map<String, dynamic>) parse) {
        final values = <T>[];
        for (final entry in (data[key] as List? ?? [])) {
          try { values.add(parse(Map<String, dynamic>.from(entry as Map))); }
          catch (_) { /* Keep valid entries. */ }
        }
        return values;
      }
      DailyPracticePlan? plan;
      try { if (data['dailyPlan'] is Map) { plan = DailyPracticePlan.fromJson(Map<String, dynamic>.from(data['dailyPlan'] as Map)); } } catch (_) {}
      state = LearningProgressState(
        mistakes: decode('mistakes', LearningMistake.fromJson),
        activities: decode('activities', PracticeActivity.fromJson),
        assessments: decode('assessments', SkillAssessment.fromJson), dailyPlan: plan,
      );
    } catch (_) {
      if (!_disposed && epoch == _epoch) {
        state = const LearningProgressState(error: 'Không đọc được lịch sử học. Hãy thử tải lại.');
      }
    }
  }

  Future<void> ensureLoaded() async {
    await _loading;
    if (_scope != await AuthService.getUserStoragePrefix()) {
      await reloadForCurrentUser();
    }
  }

  Future<void> _change(void Function() update) {
    final requestedEpoch = _epoch;
    final operation = _queue.then((_) async {
      await ensureLoaded();
      // A queued event from an account that has been left must not reach another account.
      if (_disposed || requestedEpoch != _epoch) return;
      final scope = _scope;
      if (scope == null) return;
      final before = state;
      update();
      final snapshot = state;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('${scope}learning_progress_v1', jsonEncode({
          'mistakes': snapshot.mistakes.map((m) => m.toJson()).toList(),
          'activities': snapshot.activities.map((a) => a.toJson()).toList(),
          'assessments': snapshot.assessments.map((a) => a.toJson()).toList(),
          'dailyPlan': snapshot.dailyPlan?.toJson(),
        }));
      } catch (_) {
        if (!_disposed && requestedEpoch == _epoch) {
          state = before.copyWith(error: 'Chưa lưu được dữ liệu. Hãy thử lại trước khi đóng app.');
        }
        rethrow;
      }
    });
    _queue = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<void> addMistake({required String source, required String original,
    required String corrected, required String explanation}) => _change(() {
      if (original.trim().isEmpty || corrected.trim().isEmpty ||
          normalizePracticeAnswer(original) == normalizePracticeAnswer(corrected)) return;
      final key = '${source.toLowerCase()}:${normalizePracticeAnswer(original)}';
      final now = DateTime.now();
      final others = state.mistakes.where((m) => m.id != key).toList();
      state = state.copyWith(mistakes: [LearningMistake(id: key, source: source,
        original: original.trim(), corrected: corrected.trim(), explanation: explanation.trim(),
        createdAt: now, nextReviewAt: now), ...others].take(300).toList());
    });

  List<PracticeActivity> _withActivity(PracticeActivity activity) {
    final day = practiceDay(activity.completedAt);
    if (state.activities.any((a) => a.kind == activity.kind && a.sourceId == activity.sourceId && practiceDay(a.completedAt) == day)) {
      return state.activities;
    }
    return [...state.activities, activity].reversed.take(1500).toList().reversed.toList();
  }

  Future<void> recordActivity({required String kind, required String sourceId,
    int score = 100, int itemCount = 1}) => _change(() {
      if (kind.isEmpty || sourceId.isEmpty) return;
      state = state.copyWith(activities: _withActivity(PracticeActivity(kind: kind,
        sourceId: sourceId, completedAt: DateTime.now(), score: score.clamp(0, 100),
        itemCount: itemCount.clamp(1, 100))));
    });

  Future<bool> reviewMistake(String id, String answer) async {
    var correct = false;
    await _change(() {
      final matches = state.mistakes.where((m) => m.id == id);
      if (matches.isEmpty) return;
      final mistake = matches.first;
      correct = normalizePracticeAnswer(answer) == normalizePracticeAnswer(mistake.corrected);
      final now = DateTime.now();
      // Repeating immediately does not count as a second successful recall.
      final reviewedToday = state.doneIds('mistake', practiceDay(now)).contains(id);
      state = state.copyWith(mistakes: state.mistakes.map((m) => m.id == id
          ? (correct && reviewedToday ? m : m.reviewed(correct, now)) : m).toList());
      if (correct) {
        state = state.copyWith(activities: _withActivity(PracticeActivity(kind: 'mistake', sourceId: id, completedAt: now)));
      }
    });
    return correct;
  }

  Future<void> saveAssessment(SkillAssessment result) => _change(() {
    if (state.assessments.any((a) => a.id == result.id)) return;
    final checked = SkillAssessment.fromJson(result.toJson());
    state = state.copyWith(assessments: [...state.assessments, checked].reversed.take(52).toList().reversed.toList());
    state = state.copyWith(activities: _withActivity(PracticeActivity(kind: 'assessment',
      sourceId: checked.id, completedAt: checked.completedAt, score: checked.overallScore)));
  });

  Future<void> ensureDailyPlan({required List<String> dueWordIds,
    required List<String> fallbackWordIds}) => _change(() {
      final day = practiceDay(DateTime.now());
      if (state.dailyPlan?.day == day) return;
      final words = <String>{...dueWordIds, ...fallbackWordIds}.take(3).toList();
      final mistakes = state.dueMistakes;
      state = state.copyWith(dailyPlan: DailyPracticePlan(day: day, wordIds: words,
        mistakeId: mistakes.isEmpty ? null : mistakes.first.id));
    });

  Future<bool> claimDailyReward() async {
    await ensureLoaded();
    final plan = state.dailyPlan;
    if (plan == null || plan.day != practiceDay(DateTime.now()) ||
        state.dailyStepsCompleted(plan) < 3 || plan.rewardClaimed) return false;
    final epoch = _epoch;
    final awarded = await ref.read(userStatsProvider.notifier).claimRoleplayReward(
      'daily_practice_${plan.day}', gemsEarned: 15, xpEarned: 40);
    if (epoch != _epoch || _scope != await AuthService.getUserStoragePrefix()) return false;
    await _change(() { state = state.copyWith(dailyPlan: plan.claimed()); });
    return awarded;
  }
}

final learningProgressProvider = NotifierProvider<LearningProgressNotifier, LearningProgressState>(LearningProgressNotifier.new);
