import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../providers/learning_progress_provider.dart';
import '../../services/auth_service.dart';
import '../../services/practice_audio.dart';
import '../../services/practice_content.dart';
import 'practice_widgets.dart';

class ListeningScreen extends ConsumerStatefulWidget {
  const ListeningScreen({super.key});
  @override
  ConsumerState<ListeningScreen> createState() => _ListeningScreenState();
}

class _ListeningScreenState extends ConsumerState<ListeningScreen>
    with WidgetsBindingObserver {
  final _audio = PracticeAudio();
  final _answer = TextEditingController();
  ListeningPassage? _passage;
  String _level = 'A2';
  String? _scope;
  String? _error;
  int _index = 0;
  int _variant = 0;
  int _generation = 0;
  bool _loading = true;
  bool _playing = false;
  bool _heard = false;
  bool _finished = false;
  bool _saving = false;
  bool _saved = false;
  bool _transitioning = false;
  bool _revealed = false;
  DictationComparison? _comparison;
  final List<int?> _scores = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_load);
  }

  Future<void> _load() async {
    await ref.read(learningProgressProvider.notifier).ensureLoaded();
    final scope = await AuthService.getUserStoragePrefix();
    if (!mounted) return;
    setState(() {
      _scope = scope;
      _level = ref.read(learningProgressProvider).recommendedLevel;
      _variant = ref
          .read(learningProgressProvider)
          .activities
          .where((a) => a.kind == 'listening')
          .length;
      _loading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _generation++;
      _audio.stop().catchError((Object _) {});
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _audio.dispose();
    _answer.dispose();
    super.dispose();
  }

  void _start() {
    _generation++;
    _audio.stop().catchError((Object _) {});
    setState(() {
      _passage = PracticeContent.passageFor(_level, variant: _variant++);
      _index = 0;
      _scores.clear();
      _finished = false;
      _saved = false;
      _playing = false;
      _heard = false;
      _revealed = false;
      _error = null;
      _comparison = null;
      _answer.clear();
    });
  }

  Future<void> _listen({bool slow = false}) async {
    if (_playing || _passage == null) return;
    final generation = ++_generation;
    setState(() {
      _playing = true;
      _error = null;
    });
    try {
      await _audio.speak(_passage!.sentences[_index], slow: slow);
      if (mounted && generation == _generation) setState(() => _heard = true);
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _error =
              'Chưa phát được giọng đọc tiếng Anh. Kiểm tra âm lượng hoặc giọng đọc của thiết bị rồi thử lại. Bạn cũng có thể xem câu mẫu mà không tính điểm.',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _playing = false);
      }
    }
  }

  Future<bool> _sameAccount() async =>
      _scope == await AuthService.getUserStoragePrefix();
  Future<void> _check() async {
    if (!_heard ||
        _answer.text.trim().isEmpty ||
        _comparison != null ||
        _revealed) {
      return;
    }
    final sentence = _passage!.sentences[_index];
    final answer = _answer.text.trim();
    final title = _passage!.title;
    final result = PracticeContent.compare(sentence, answer);
    setState(() {
      _comparison = result;
      _scores.add(result.score);
    });
    if (!result.isExact && await _sameAccount() && mounted) {
      try {
        await ref
            .read(learningProgressProvider.notifier)
            .addMistake(
              source: 'Nghe chép chính tả',
              original: answer,
              corrected: sentence,
              explanation:
                  'Câu trong bài “$title”. Nghe lại và chú ý những từ bị thiếu hoặc nghe nhầm.',
            );
      } catch (_) {
        if (mounted) {
          setState(
            () =>
                _error = 'Đã chấm câu trả lời nhưng chưa lưu được vào sổ lỗi.',
          );
        }
      }
    }
  }

  void _reveal() {
    _generation++;
    _audio.stop().catchError((Object _) {});
    setState(() {
      _revealed = true;
      _playing = false;
      _scores.add(null);
    });
  }

  Future<void> _next() async {
    if (_transitioning) {
      return;
    }
    setState(() => _transitioning = true);
    _generation++;
    await _audio.stop().catchError((Object _) {});
    if (!mounted) return;
    if (_index + 1 == _passage!.sentences.length) {
      setState(() => _finished = true);
      await _save();
      if (mounted) {
        setState(() => _transitioning = false);
      }
    } else {
      setState(() {
        _index++;
        _transitioning = false;
        _heard = false;
        _revealed = false;
        _comparison = null;
        _answer.clear();
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_scores.any((s) => s == null) || _saved || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (!await _sameAccount()) throw StateError('Account changed');
      if (!mounted) return;
      await ref
          .read(learningProgressProvider.notifier)
          .recordActivity(
            kind: 'listening',
            sourceId: _passage!.id,
            score: _average,
            itemCount: _scores.length,
          );
      if (mounted) setState(() => _saved = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa lưu được buổi nghe. Hãy thử lại để giữ tiến độ.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  int get _average {
    final actual = _scores.whereType<int>().toList();
    return actual.isEmpty
        ? 0
        : (actual.reduce((a, b) => a + b) / actual.length).round();
  }

  Widget _button(String label, VoidCallback? action, {IconData? icon}) =>
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          onPressed: action,
          icon: Icon(icon ?? Icons.arrow_forward_rounded),
          label: Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) => PracticePage(
    title: 'Nghe và chép chính tả',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_loading)
          const LinearProgressIndicator()
        else if (_passage == null) ...[
          const PracticeHeading(
            'Nghe kỹ hơn, hiểu rõ hơn',
            'Mỗi lượt gồm 3 câu ngắn. Nghe, viết lại rồi đối chiếu từng từ. Giọng đọc dùng tiếng Anh trên thiết bị của bạn.',
          ),
          DropdownButtonFormField<String>(
            initialValue: _level,
            decoration: const InputDecoration(labelText: 'Độ khó'),
            items: ['A1', 'A2', 'B1', 'B2']
                .map(
                  (l) => DropdownMenuItem(
                    value: l,
                    child: Text(
                      '$l · ${l == 'A1'
                          ? 'Câu quen thuộc'
                          : l == 'A2'
                          ? 'Giao tiếp hằng ngày'
                          : l == 'B1'
                          ? 'Câu dài và nối ý'
                          : 'Ý phức tạp hơn'}',
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _level = v);
            },
          ),
          const SizedBox(height: 24),
          _button('Bắt đầu nghe', _start, icon: Icons.headphones_rounded),
        ] else if (_finished) ...[
          const PracticeHeading(
            'Đã kết thúc lượt nghe',
            'Đối chiếu những từ nghe nhầm rồi thử lại ở lượt tiếp theo.',
          ),
          Text(
            '${_passage!.title} · ${_passage!.level}',
            style: const TextStyle(fontSize: 16, color: AppColors.textMedium),
          ),
          const SizedBox(height: 16),
          PracticeNotice(
            '${_scores.whereType<int>().length}/3 câu có trả lời${_scores.whereType<int>().isNotEmpty ? ' · Trung bình $_average%' : ''}.',
          ),
          for (var i = 0; i < _scores.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _scores[i] == null
                    ? Icons.visibility_outlined
                    : Icons.check_circle_outline,
                color: _scores[i] == null ? AppColors.orange : AppColors.green,
              ),
              title: Text('Câu ${i + 1}'),
              trailing: Text(
                _scores[i] == null ? 'Đã xem mẫu' : '${_scores[i]}%',
              ),
            ),
          if (_scores.any((s) => s == null))
            const PracticeNotice(
              'Lượt này có câu đã xem trước đáp án nên chưa được ghi là hoàn thành bài nghe. Bạn có thể luyện thêm một lượt mới.',
            )
          else if (_saved)
            const PracticeNotice(
              'Đã lưu tiến độ. Những câu cần sửa đã được thêm vào sổ lỗi.',
            )
          else if (_saving)
            const LinearProgressIndicator(),
          if (_error != null) PracticeNotice(_error!, error: true),
          if (!_saved && !_saving && !_scores.any((s) => s == null))
            _button('Thử lưu lại', _save, icon: Icons.save_outlined),
          const SizedBox(height: 20),
          _button(
            'Nghe một lượt mới',
            _saving ? null : _start,
            icon: Icons.replay_rounded,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
              onPressed: () => Navigator.pop(context),
              child: const Text('Về khu luyện tập'),
            ),
          ),
        ] else ...[
          Text(
            '${_passage!.level} · ${_passage!.title}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.green,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Câu ${_index + 1} / ${_passage!.sentences.length}',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: AppColors.forest,
            ),
          ),
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: _index / _passage!.sentences.length,
            minHeight: 6,
            semanticsLabel: 'Tiến độ bài nghe',
          ),
          const SizedBox(height: 28),
          _button(
            _playing
                ? 'Đang đọc câu…'
                : _heard
                ? 'Nghe lại câu'
                : 'Nghe câu',
            _playing ? null : () => _listen(),
            icon: Icons.volume_up_outlined,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _playing ? null : () => _listen(slow: true),
                icon: const Icon(Icons.slow_motion_video_rounded),
                label: const Text('Nghe chậm'),
              ),
              if (_playing)
                TextButton.icon(
                  onPressed: () {
                    _generation++;
                    _audio.stop().catchError((Object _) {});
                    setState(() => _playing = false);
                  },
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Dừng đọc'),
                ),
            ],
          ),
          if (_error != null) PracticeNotice(_error!, error: true),
          const SizedBox(height: 16),
          if (!_revealed)
            TextField(
              controller: _answer,
              minLines: 3,
              maxLines: 6,
              enabled: _comparison == null && _heard,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Bạn nghe được câu gì?',
                alignLabelWithHint: true,
                helperText: !_heard
                    ? 'Bấm nghe trước khi viết câu trả lời.'
                    : 'Không cần phân biệt chữ hoa hoặc dấu câu.',
              ),
              onChanged: (_) => setState(() {}),
            ),
          if (_comparison != null || _revealed) ...[
            const SizedBox(height: 24),
            Text(
              _revealed
                  ? 'Câu mẫu · Không tính điểm'
                  : 'Đối chiếu · ${_comparison!.score}%',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SelectableText(
              _passage!.sentences[_index],
              style: const TextStyle(
                fontSize: 21,
                height: 1.5,
                color: AppColors.forest,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _passage!.translations[_index],
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppColors.textMedium,
              ),
            ),
            if (_comparison != null) ...[
              const SizedBox(height: 16),
              if (_comparison!.isExact)
                const PracticeNotice('Bạn nghe và viết đúng cả câu.')
              else
                for (final word in _comparison!.words.where(
                  (w) => w.difference != WordDifference.correct,
                ))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      switch (word.difference) {
                        WordDifference.missing => 'Thiếu từ: ${word.expected}',
                        WordDifference.extra => 'Thừa từ: ${word.actual}',
                        _ =>
                          'Bạn viết “${word.actual}” → Câu mẫu: “${word.expected}”',
                      },
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.5,
                        color: AppColors.redShadow,
                      ),
                    ),
                  ),
            ],
            const SizedBox(height: 24),
            _button(
              _index == 2 ? 'Xem kết quả lượt nghe' : 'Nghe câu tiếp theo',
              _transitioning ? null : _next,
            ),
          ] else ...[
            const SizedBox(height: 24),
            _button(
              'Kiểm tra câu trả lời',
              !_playing && _heard && _answer.text.trim().isNotEmpty
                  ? _check
                  : null,
              icon: Icons.check_rounded,
            ),
            const SizedBox(height: 12),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _reveal,
              child: const Text('Xem câu mẫu · Không tính điểm'),
            ),
          ],
        ],
      ],
    ),
  );
}
