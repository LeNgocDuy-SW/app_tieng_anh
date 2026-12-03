import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../providers/learning_progress_provider.dart';
import '../../providers/vocabulary_provider.dart';
import 'assessment_screen.dart';
import 'challenge_screen.dart';
import 'daily_practice_screen.dart';
import 'listening_screen.dart';
import 'mistake_notebook_screen.dart';
import 'practice_widgets.dart';
import 'review_screen.dart';

class PracticeHubScreen extends ConsumerWidget {
  const PracticeHubScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(learningProgressProvider);
    final vocabulary = ref.watch(vocabularyProvider);
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    return PracticePage(title: 'Luyện tập', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PracticeHeading('Học điều bạn cần hôm nay',
        'Ôn đúng lúc, sửa lỗi cũ và dùng tiếng Anh trong một tình huống thực tế.'),
      if (progress.isLoading) const LinearProgressIndicator(),
      if (progress.error != null) ...[
        PracticeNotice(progress.error!, error: true),
        TextButton(onPressed: () => ref.read(learningProgressProvider.notifier).reloadForCurrentUser(), child: const Text('Tải lại lịch sử')),
      ],
      Material(color: AppColors.greenBackground, borderRadius: BorderRadius.circular(20),
        child: InkWell(borderRadius: BorderRadius.circular(20), onTap: () => open(const DailyPracticeScreen()),
          child: Padding(padding: const EdgeInsets.all(24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('BUỔI HỌC HÔM NAY', style: TextStyle(fontSize: 12, letterSpacing: 1.2, color: AppColors.green, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const Text('Khoảng 10 phút, ba bước nhỏ', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: AppColors.forest)),
            const SizedBox(height: 12),
            Text('${vocabulary.dueWords.length} từ đến hạn · ${progress.dueMistakes.length} câu cần ôn', style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.textMedium)),
            const SizedBox(height: 20),
            const Row(children: [Expanded(child: Text('Mở buổi học', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.green))), Icon(Icons.arrow_forward_rounded, color: AppColors.green)]),
          ])))),
      const SizedBox(height: 24),
      PracticeLink(icon: Icons.history_rounded, title: 'Ôn từ đúng lúc',
        subtitle: 'Nhớ thì giãn lịch, quên thì gặp lại sớm.', trailing: '${vocabulary.dueWords.length} từ đến hạn', onTap: () => open(const ReviewScreen())),
      const Divider(height: 1),
      PracticeLink(icon: Icons.edit_note_rounded, title: 'Sổ lỗi cá nhân',
        subtitle: 'Biến câu từng sai thành bài luyện của riêng bạn.', trailing: '${progress.dueMistakes.length} câu cần ôn', onTap: () => open(const MistakeNotebookScreen())),
      const Divider(height: 1),
      PracticeLink(icon: Icons.headphones_rounded, title: 'Nghe và chép chính tả',
        subtitle: 'Nghe câu ngắn, viết lại và tìm từ nghe nhầm.', onTap: () => open(const ListeningScreen())),
      const Divider(height: 1),
      PracticeLink(icon: Icons.forum_outlined, title: 'Thử thách giao tiếp',
        subtitle: 'Đặt phòng, gọi món hoặc mua vé với yêu cầu cụ thể.', onTap: () => open(const ChallengeScreen())),
      const Divider(height: 1),
      PracticeLink(icon: Icons.insights_rounded, title: 'Đánh giá và tiến bộ',
        subtitle: progress.latestAssessment == null ? 'Làm bài đầu vào để chọn độ khó phù hợp.' : 'Gợi ý hiện tại: ${progress.recommendedLevel} · Ưu tiên ${progress.latestAssessment!.weakestSkill.toLowerCase()}.',
        onTap: () => open(AssessmentScreen(weekly: progress.latestAssessment != null))),
      if (progress.latestAssessment != null) TextButton(
        onPressed: () => open(const AssessmentScreen()), child: const Text('Làm lại bài đánh giá đầu vào')),
    ]));
  }
}

class PracticeHomeEntry extends ConsumerWidget {
  const PracticeHomeEntry({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(vocabularyProvider).dueWords.length;
    return Material(color: AppColors.blueLight, borderRadius: BorderRadius.circular(18),
      child: InkWell(borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PracticeHubScreen())),
        child: Padding(padding: const EdgeInsets.all(20), child: Row(children: [
          const ExcludeSemantics(child: Icon(Icons.tune_rounded, color: AppColors.blue, size: 28)),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Luyện tập dành cho bạn', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('$due từ đến hạn · Mở buổi học 10 phút', style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.textMedium)),
          ])),
          const SizedBox(width: 8),
          const Icon(Icons.arrow_forward_rounded, color: AppColors.blue),
        ]))));
  }
}
