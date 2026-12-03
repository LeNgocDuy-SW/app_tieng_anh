
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/models/learning_progress.dart';
import 'package:capylingo/providers/learning_progress_provider.dart';
import 'package:capylingo/providers/user_stats_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({
    'auth_is_logged_in': true, 'auth_current_username': 'alice',
  }));
  Future<ProviderContainer> create() async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(learningProgressProvider.notifier).ensureLoaded();
    return c;
  }
  test('mistakes deduplicate, require separated recalls and survive reopening', () async {
    final c = await create();
    final n = c.read(learningProgressProvider.notifier);
    for (var i = 0; i < 2; i++) {
      await n.addMistake(source: 'Hội thoại', original: 'Yesterday I go home.',
        corrected: 'Yesterday I went home.', explanation: 'Dùng quá khứ.');
    }
    expect(c.read(learningProgressProvider).mistakes.length, 1);
    final id = c.read(learningProgressProvider).mistakes.single.id;
    expect(await n.reviewMistake(id, 'Yesterday I go home'), false);
    expect(await n.reviewMistake(id, 'yesterday I went home!'), true);
    expect(await n.reviewMistake(id, 'Yesterday I went home.'), true);
    expect(c.read(learningProgressProvider).mistakes.single.successfulReviews, 1);
    expect(c.read(learningProgressProvider).dueMistakes, isEmpty);
    final reopened = await create();
    expect(reopened.read(learningProgressProvider).mistakes.single.successfulReviews, 1);
    expect(reopened.read(learningProgressProvider).activities.single.kind, 'mistake');
  });
  test('a second correct recall on another date resolves a mistake', () async {
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));
    final m = LearningMistake(id:'m', source:'Hội thoại', original:'I go yesterday',
      corrected:'I went yesterday', explanation:'Quá khứ', createdAt:yesterday,
      nextReviewAt:yesterday, successfulReviews:1);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('u_alice_learning_progress_v1', jsonEncode({
      'mistakes':[m.toJson()], 'activities':[
        PracticeActivity(kind:'mistake', sourceId:'m', completedAt:yesterday).toJson()
      ], 'assessments':[],
    }));
    final c = await create();
    await c.read(learningProgressProvider.notifier).reviewMistake('m','I went yesterday');
    expect(c.read(learningProgressProvider).mistakes.single.isResolved, true);
  });
  test('account changes clear visible history and keep storage separate', () async {
    final c = await create();
    final n = c.read(learningProgressProvider.notifier);
    await n.addMistake(source:'Nghe',original:'I go',corrected:'I went',explanation:'Past');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_current_username','bob');
    await n.reloadForCurrentUser();
    expect(c.read(learningProgressProvider).mistakes, isEmpty);
    await n.recordActivity(kind:'listening',sourceId:'bob_passage');
    await prefs.setString('auth_current_username','alice');
    await n.reloadForCurrentUser();
    expect(c.read(learningProgressProvider).mistakes.length,1);
    expect(c.read(learningProgressProvider).activities,isEmpty);
  });
  test('daily plan is stable and all three real steps gate an idempotent reward', () async {
    final c = await create();
    final n = c.read(learningProgressProvider.notifier);
    await c.read(userStatsProvider.notifier).reloadForCurrentUser();
    final before = c.read(userStatsProvider).totalXp;
    await n.ensureDailyPlan(dueWordIds:['w1','w2'], fallbackWordIds:[]);
    await n.ensureDailyPlan(dueWordIds:['newword'], fallbackWordIds:[]);
    expect(c.read(learningProgressProvider).dailyPlan!.wordIds,['w1','w2']);
    expect(await n.claimDailyReward(),false);
    await n.recordActivity(kind:'review',sourceId:'w1');
    await n.recordActivity(kind:'review',sourceId:'w1');
    await n.recordActivity(kind:'review',sourceId:'w2');
    await n.recordActivity(kind:'listening',sourceId:'passage');
    expect(await n.claimDailyReward(),false);
    await n.recordActivity(kind:'challenge',sourceId:'hotel',score:50);
    expect(await n.claimDailyReward(),true);
    expect(await n.claimDailyReward(),false);
    expect(c.read(userStatsProvider).totalXp,before+40);
    expect(c.read(learningProgressProvider).activities.length,4);
    final reopened = await create();
    expect(reopened.read(learningProgressProvider).dailyPlan!.rewardClaimed,true);
  });
  test('assessment data persists and recommends the measured weak skill', () async {
    final c = await create();
    await c.read(learningProgressProvider.notifier).saveAssessment(SkillAssessment(
      id:'one', completedAt:DateTime.now(), isWeekly:false,
      vocabularyScore:90,listeningScore:55,speakingScore:65));
    final reopened = await create();
    final state = reopened.read(learningProgressProvider);
    expect(state.latestAssessment!.weakestSkill,'Nghe');
    expect(state.recommendedLevel,'B1');
    expect(state.assessments.length,1);
  });
}
