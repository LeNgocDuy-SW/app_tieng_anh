import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../models/learning_progress.dart';
import '../../providers/learning_progress_provider.dart';
import '../../providers/vocabulary_provider.dart';
import 'challenge_screen.dart';
import 'listening_screen.dart';
import 'mistake_notebook_screen.dart';
import 'practice_widgets.dart';
import 'review_screen.dart';

class DailyPracticeScreen extends ConsumerStatefulWidget {
  const DailyPracticeScreen({super.key});
  @override
  ConsumerState<DailyPracticeScreen> createState() => _DailyPracticeScreenState();
}

class _DailyPracticeScreenState extends ConsumerState<DailyPracticeScreen> {
  bool _preparing = true;
  bool _claiming = false;
  String? _error;
  @override
  void initState() { super.initState(); Future.microtask(_prepare); }
  Future<void> _prepare() async {
    try {
      await ref.read(learningProgressProvider.notifier).ensureLoaded();
      await ref.read(vocabularyProvider.notifier).reloadForCurrentUser();
      if (!mounted) return;
      final vocab = ref.read(vocabularyProvider);
      await ref.read(learningProgressProvider.notifier).ensureDailyPlan(
        dueWordIds: vocab.dueWords.map((w) => w.id).toList(), fallbackWordIds: const []);
    } catch (_) { if (mounted) setState(() => _error = 'Chưa chuẩn bị được buổi học. Hãy thử lại.'); }
    finally { if (mounted) setState(() => _preparing = false); }
  }
  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }
  Future<void> _claim() async {
    setState(() { _claiming = true; _error = null; });
    try { await ref.read(learningProgressProvider.notifier).claimDailyReward(); }
    catch (_) { if (mounted) setState(() => _error = 'Chưa lưu được phần thưởng. Hãy thử lại.'); }
    finally { if (mounted) setState(() => _claiming = false); }
  }
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(learningProgressProvider);
    final plan = state.dailyPlan;
    if (_preparing || state.isLoading) return const PracticePage(title: 'Buổi học hôm nay', child: Column(children: [LinearProgressIndicator(), SizedBox(height: 20), Text('Đang chọn bài phù hợp với bạn…')]));
    if (plan == null || plan.day != practiceDay(DateTime.now())) return PracticePage(title: 'Buổi học hôm nay', child: Column(children: [PracticeNotice(_error ?? 'Buổi học mới chưa sẵn sàng.', error: true), FilledButton(onPressed: _prepare, child: const Text('Thử lại'))]));
    final done = state.dailyStepsCompleted(plan);
    final reviewIds = state.doneIds('review', plan.day);
    final reviewed = plan.wordIds.where(reviewIds.contains).length;
    final reviewDone = reviewed >= plan.wordIds.length;
    final mistakeMatches = state.mistakes.where((m) => m.id == plan.mistakeId);
    final mistake = mistakeMatches.isEmpty ? null : mistakeMatches.first;
    final middleDone = plan.mistakeId == null ? state.doneIds('listening', plan.day).isNotEmpty : state.doneIds('mistake', plan.day).contains(plan.mistakeId);
    final challengeDone = state.doneIds('challenge', plan.day).isNotEmpty;
    return PracticePage(title: 'Buổi học hôm nay', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PracticeHeading('Một chút mỗi ngày', 'Khoảng 10 phút cho từ đến hạn, một câu cần sửa và một cuộc trò chuyện. Tiến độ tự ghi nhận khi bạn thực hành.'),
      Text('$done/3 bước hoàn thành', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      LinearProgressIndicator(value: done / 3, minHeight: 8, borderRadius: BorderRadius.circular(8), semanticsLabel: 'Tiến độ buổi học', semanticsValue: '$done trên 3 bước'),
      const SizedBox(height: 24),
      if (_error != null || state.error != null) PracticeNotice(_error ?? state.error!, error: true),
      PracticeLink(icon: reviewDone ? Icons.check_circle_outline : Icons.history_rounded,
        title: '1. Ôn từ đến hạn',
        subtitle: plan.wordIds.isEmpty ? 'Chưa có từ đến hạn. Bạn đã hoàn thành bước này.' : '$reviewed/${plan.wordIds.length} từ đã ôn. Tự đánh giá sau khi nhớ lại nghĩa.',
        trailing: reviewDone ? 'Đã hoàn thành' : 'Khoảng 2 phút',
        onTap: () => _open(ReviewScreen(wordIds: plan.wordIds))),
      const Divider(height: 1),
      PracticeLink(icon: middleDone ? Icons.check_circle_outline : plan.mistakeId == null ? Icons.headphones_rounded : Icons.edit_note_rounded,
        title: plan.mistakeId == null ? '2. Nghe và viết lại' : '2. Sửa một câu từng sai',
        subtitle: plan.mistakeId == null ? 'Hoàn thành một lượt chép chính tả để luyện nghe.' : 'Nhớ lại cách sửa: ${mistake?.original ?? 'Mở sổ lỗi để luyện câu đã chọn.'}',
        trailing: middleDone ? 'Đã hoàn thành' : 'Khoảng 3 phút',
        onTap: () => _open(plan.mistakeId == null ? const ListeningScreen() : mistake == null ? const MistakeNotebookScreen() : MistakePracticeScreen(mistake: mistake))),
      const Divider(height: 1),
      PracticeLink(icon: challengeDone ? Icons.check_circle_outline : Icons.forum_outlined,
        title: '3. Giải quyết một tình huống',
        subtitle: 'Trò chuyện với AI và nhận đánh giá theo yêu cầu của tình huống.',
        trailing: challengeDone ? 'Đã hoàn thành' : 'Khoảng 5 phút · Cần kết nối AI',
        onTap: () => _open(const ChallengeScreen())),
      const SizedBox(height: 24),
      if (plan.rewardClaimed) const PracticeNotice('Đã nhận 40 XP và 15 gems cho buổi học hôm nay. Hẹn bạn ngày mai!')
      else SizedBox(width: double.infinity, child: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
        onPressed: done == 3 && !_claiming ? _claim : null,
        icon: const Icon(Icons.check_rounded),
        label: Text(_claiming ? 'Đang lưu…' : 'Hoàn thành buổi học · +40 XP'))),
      const SizedBox(height: 12),
      const Text('Thời lượng là gợi ý. Buổi học được giữ nguyên trong ngày để bạn có thể quay lại tiếp tục.', style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.textMedium)),
    ]));
  }
}
