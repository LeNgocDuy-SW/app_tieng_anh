import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../models/learning_progress.dart';
import '../../providers/learning_progress_provider.dart';
import 'practice_widgets.dart';

class MistakeNotebookScreen extends ConsumerStatefulWidget {
  const MistakeNotebookScreen({super.key});
  @override
  ConsumerState<MistakeNotebookScreen> createState() => _MistakeNotebookScreenState();
}

class _MistakeNotebookScreenState extends ConsumerState<MistakeNotebookScreen> {
  bool _showAll = false;
  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(learningProgressProvider);
    final mistakes = _showAll ? progress.mistakes : progress.dueMistakes;
    return PracticePage(title: 'Sổ lỗi cá nhân', child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const PracticeHeading('Luyện lại điều chưa vững',
          'Các câu cần sửa từ hội thoại, bài nghe và bài học được gom lại ở đây. Nhớ đúng trong hai ngày khác nhau để đánh dấu đã nhớ.'),
        if (progress.isLoading) const LinearProgressIndicator(),
        if (progress.error != null) PracticeNotice(progress.error!, error: true),
        Wrap(spacing: 12, runSpacing: 8, children: [
          ChoiceChip(label: Text('Cần ôn (${progress.dueMistakes.length})'),
            selected: !_showAll, onSelected: (_) => setState(() => _showAll = false)),
          ChoiceChip(label: Text('Tất cả (${progress.mistakes.length})'),
            selected: _showAll, onSelected: (_) => setState(() => _showAll = true)),
        ]),
        const SizedBox(height: 20),
        if (!progress.isLoading && mistakes.isEmpty) PracticeNotice(
          progress.mistakes.isEmpty
            ? 'Chưa có lỗi được lưu. Thử một bài nghe hoặc trò chuyện với Capy; những câu cần sửa sẽ tự xuất hiện ở đây.'
            : 'Bạn đã ôn hết các câu đến hạn. Các câu vừa nhớ sẽ trở lại sau một ngày.'),
        for (final mistake in mistakes) ...[
          PracticeLink(icon: mistake.isResolved ? Icons.check_circle_outline : Icons.edit_note_rounded,
            title: mistake.original,
            subtitle: '${mistake.source} · ${mistake.isResolved ? 'Đã nhớ' : '${mistake.successfulReviews}/2 lần nhớ đúng'}',
            trailing: mistake.isResolved ? 'Luyện thêm' : 'Viết lại câu đúng',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => MistakePracticeScreen(mistake: mistake)))),
          const Divider(height: 1),
        ],
      ]));
  }
}

class MistakePracticeScreen extends ConsumerStatefulWidget {
  final LearningMistake mistake;
  const MistakePracticeScreen({super.key, required this.mistake});
  @override
  ConsumerState<MistakePracticeScreen> createState() => _MistakePracticeScreenState();
}

class _MistakePracticeScreenState extends ConsumerState<MistakePracticeScreen> {
  final _answer = TextEditingController();
  bool _busy = false;
  bool _checked = false;
  bool _correct = false;
  bool _hint = false;
  String? _error;
  @override
  void dispose() { _answer.dispose(); super.dispose(); }
  Future<void> _check() async {
    if (_answer.text.trim().isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final correct = await ref.read(learningProgressProvider.notifier)
          .reviewMistake(widget.mistake.id, _answer.text);
      if (!mounted) return;
      setState(() { _checked = true; _correct = correct; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Chưa lưu được lần luyện này. Giữ câu trả lời và thử lại nhé.');
    } finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => PracticePage(title: 'Luyện lại câu đã sai',
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PracticeHeading('Bạn sẽ sửa câu này thế nào?',
        'Viết lại theo câu sửa đã lưu. App bỏ qua chữ hoa và dấu câu; cách diễn đạt khác có thể cần bạn tự đối chiếu.'),
      Text(widget.mistake.source, style: const TextStyle(color: AppColors.textMedium)),
      const SizedBox(height: 12),
      SelectableText(widget.mistake.original, style: const TextStyle(fontSize: 23, height: 1.5, fontWeight: FontWeight.w600)),
      const SizedBox(height: 24),
      TextField(controller: _answer, enabled: !_checked && !_busy, minLines: 2, maxLines: 5,
        decoration: const InputDecoration(labelText: 'Viết câu đúng bằng tiếng Anh',
          alignLabelWithHint: true), onChanged: (_) => setState(() {})),
      const SizedBox(height: 12),
      if (!_checked) TextButton.icon(onPressed: () => setState(() => _hint = !_hint),
        icon: const Icon(Icons.lightbulb_outline), label: Text(_hint ? 'Ẩn gợi ý' : 'Xem gợi ý')),
      if (_hint && !_checked) PracticeNotice(widget.mistake.explanation.isEmpty
          ? 'Chú ý thứ tự từ, động từ và phần nội dung còn thiếu.' : widget.mistake.explanation),
      if (_error != null) PracticeNotice(_error!, error: true),
      if (_checked) ...[
        PracticeNotice(_correct ? 'Đúng câu đã lưu. Lịch ôn đã được cập nhật.' : 'Cùng đối chiếu câu sửa rồi thử lại nhé.', error: !_correct),
        SelectableText(widget.mistake.corrected, style: const TextStyle(fontSize: 20, height: 1.5, color: AppColors.green, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text(widget.mistake.explanation, style: const TextStyle(fontSize: 15, height: 1.6)),
        const SizedBox(height: 24),
      ],
      SizedBox(width: double.infinity, child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
        onPressed: _busy || (!_checked && _answer.text.trim().isEmpty) ? null : _checked
          ? () { if (_correct) { Navigator.pop(context); } else { setState(() { _checked = false; _answer.clear(); }); } }
          : _check,
        child: Text(_busy ? 'Đang lưu…' : _checked ? (_correct ? 'Về sổ lỗi' : 'Thử viết lại') : 'Kiểm tra câu sửa'))),
    ]));
}
