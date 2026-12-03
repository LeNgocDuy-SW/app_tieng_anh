import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../models/vocab_word.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/audio_service.dart';
import '../../services/spaced_repetition_service.dart';
import 'practice_widgets.dart';

class ReviewScreen extends ConsumerStatefulWidget {
  final List<String>? wordIds;
  const ReviewScreen({super.key, this.wordIds});
  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  final Set<String> _reviewedIds = {};
  List<String>? _sessionIds;
  bool _revealed = false;
  bool _saving = false;
  String? _error;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_saving) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    AudioService().stop();
    super.dispose();
  }

  Future<void> _rate(VocabWord word, String rating) async {
    if (_saving || !_revealed) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(vocabularyProvider.notifier)
          .reviewWord(word.id, rating);
      if (!mounted) return;
      if (saved) {
        setState(() {
          _reviewedIds.add(word.id);
          _revealed = false;
        });
      } else {
        setState(
          () => _error =
              'Chưa lưu được lần ôn này. Hãy thử lại; thẻ vẫn được giữ ở đây.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa lưu được lần ôn này. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vocabulary = ref.watch(vocabularyProvider);
    if (!vocabulary.isLoading && _sessionIds == null) {
      final selected = widget.wordIds?.toSet();
      _sessionIds = vocabulary.dueWords
          .where((word) => selected == null || selected.contains(word.id))
          .map((word) => word.id)
          .toList();
    }
    final byId = {for (final word in vocabulary.words) word.id: word};
    final pendingIds = (_sessionIds ?? const <String>[])
        .where((id) => !_reviewedIds.contains(id) && byId.containsKey(id))
        .toList();
    final current = pendingIds.isEmpty ? null : byId[pendingIds.first];
    final total = _sessionIds?.length ?? 0;
    final complete = total > 0 && current == null;
    final futureDates =
        vocabulary.words
            .map((word) => word.nextReviewDate)
            .where((date) => date.isAfter(DateTime.now()))
            .toList()
          ..sort();
    return PopScope(
      canPop: !_saving,
      child: PracticePage(
        title: 'Ôn từ đúng lúc',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PracticeHeading(
              'Nhớ lại trước khi xem đáp án',
              'Tự nhớ nghĩa của từ, rồi chọn mức phù hợp. App hẹn lần ôn tiếp theo dựa trên câu trả lời của bạn.',
            ),
            if (vocabulary.isLoading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 16),
              const Text('Đang đọc lịch ôn của bạn…'),
            ] else if (current == null) ...[
              Icon(
                complete
                    ? Icons.task_alt_rounded
                    : Icons.event_available_outlined,
                size: 48,
                color: AppColors.green,
              ),
              const SizedBox(height: 16),
              Text(
                complete
                    ? 'Đã ôn ${_reviewedIds.length} từ'
                    : 'Chưa có từ đến hạn',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                complete
                    ? 'Lịch ôn đã được lưu. Từ bạn chưa nhớ sẽ trở lại sau 10 phút.'
                    : 'Bạn có thể học một bộ từ mới hoặc quay lại khi có từ cần ôn.',
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.6,
                  color: AppColors.textMedium,
                ),
              ),
              if (futureDates.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Lần ôn gần nhất: ${_dateLabel(futureDates.first)}',
                  style: const TextStyle(fontSize: 14, color: AppColors.green),
                ),
              ],
              const SizedBox(height: 24),
              if (vocabulary.dueWords.isNotEmpty && complete)
                OutlinedButton(
                  onPressed: () => setState(() {
                    _sessionIds = null;
                    _reviewedIds.clear();
                    _revealed = false;
                  }),
                  child: const Text('Kiểm tra các từ đến hạn khác'),
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Quay lại luyện tập'),
              ),
            ] else ...[
              Text(
                '${_reviewedIds.length}/$total từ đã ôn',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: total == 0 ? 0 : _reviewedIds.length / total,
                minHeight: 7,
                borderRadius: BorderRadius.circular(7),
                semanticsLabel: 'Tiến độ ôn từ',
                semanticsValue: '${_reviewedIds.length} trên $total từ',
              ),
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border.all(color: AppColors.cardBorder),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SelectableText(
                            current.word,
                            style: const TextStyle(
                              fontSize: 32,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              color: AppColors.forest,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Nghe cách đọc từ',
                          onPressed: _saving
                              ? null
                              : () => AudioService().speakWord(current.word),
                          icon: const Icon(
                            Icons.volume_up_outlined,
                            color: AppColors.green,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${current.partOfSpeech}  ${current.ipa}',
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.5,
                        color: AppColors.textMedium,
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (!_revealed)
                      const Text(
                        'Từ này có nghĩa là gì?',
                        style: TextStyle(fontSize: 18),
                      )
                    else ...[
                      SelectableText(
                        current.meaning,
                        style: const TextStyle(
                          fontSize: 24,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: AppColors.green,
                        ),
                      ),
                      if (current.exampleSentence.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        SelectableText(
                          current.exampleSentence,
                          style: const TextStyle(fontSize: 17, height: 1.6),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          current.exampleTranslation,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.6,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (!_revealed)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 52),
                    ),
                    onPressed: () => setState(() => _revealed = true),
                    child: const Text('Xem đáp án'),
                  ),
                )
              else ...[
                const Text(
                  'Bạn nhớ từ này thế nào?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 12) / 2;
                    const labels = {
                      'Again': 'Chưa nhớ',
                      'Hard': 'Hơi khó',
                      'Good': 'Đã nhớ',
                      'Easy': 'Rất dễ',
                    };
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final rating in SpacedRepetitionService.ratings)
                          SizedBox(
                            width: width,
                            child: OutlinedButton(
                              onPressed: _saving
                                  ? null
                                  : () => _rate(current, rating),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 72),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 12,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    labels[rating]!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    SpacedRepetitionService.intervalLabel(
                                      current,
                                      rating,
                                    ),
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
              if (_saving)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: LinearProgressIndicator(),
                ),
            ],
            if (_error != null || vocabulary.storageError != null) ...[
              const SizedBox(height: 16),
              PracticeNotice(_error ?? vocabulary.storageError!, error: true),
              if (!_saving && current == null)
                TextButton(
                  onPressed: () async {
                    await ref
                        .read(vocabularyProvider.notifier)
                        .reloadForCurrentUser();
                    if (mounted) {
                      setState(() {
                        _sessionIds = null;
                        _error = null;
                      });
                    }
                  },
                  child: const Text('Tải lại lịch ôn'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(date, now)) {
      return 'hôm nay, ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }
    return '${date.day}/${date.month}/${date.year}';
  }
}
