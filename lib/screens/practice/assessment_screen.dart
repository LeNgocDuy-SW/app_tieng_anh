import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../models/learning_progress.dart';
import '../../providers/learning_progress_provider.dart';
import '../../services/auth_service.dart';
import '../../services/practice_audio.dart';
import '../../services/practice_content.dart';
import '../../services/speech_service.dart';
import 'practice_widgets.dart';

enum _AssessmentStage { intro, vocabulary, listening, speaking, result }

class AssessmentScreen extends ConsumerStatefulWidget {
  final bool weekly;
  const AssessmentScreen({super.key, this.weekly = false});
  @override
  ConsumerState<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends ConsumerState<AssessmentScreen>
    with WidgetsBindingObserver {
  final _audio = PracticeAudio();
  final _answer = TextEditingController();
  _AssessmentStage _stage = _AssessmentStage.intro;
  String? _scope;
  String? _error;
  bool _loading = true;
  bool _playing = false;
  bool _heard = false;
  bool _checked = false;
  bool _recording = false;
  bool _saving = false;
  bool _saved = false;
  bool _listeningSkipped = false;
  int _form = 0;
  int _index = 0;
  int _generation = 0;
  int? _selected;
  int? _speakingScore;
  String _spoken = '';
  final List<bool> _vocabularyAnswers = [];
  final List<int?> _listeningScores = [];
  DictationComparison? _comparison;
  SkillAssessment? _result;

  List<VocabularyQuestion> get _questions =>
      PracticeContent.vocabularyForms[_form %
          PracticeContent.vocabularyForms.length];
  List<String> get _listening => PracticeContent.assessmentListening(_form);
  String get _speechTarget => PracticeContent.assessmentSpeaking(_form);
  int get _vocabularyScore => _vocabularyAnswers.isEmpty
      ? 0
      : (100 *
                _vocabularyAnswers.where((v) => v).length /
                _vocabularyAnswers.length)
            .round();
  int? get _listeningScore =>
      _listeningScores.length != 3 || _listeningScores.any((v) => v == null)
      ? null
      : (_listeningScores.whereType<int>().reduce((a, b) => a + b) / 3).round();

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
      _form = ref.read(learningProgressProvider).assessments.length;
      _loading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _generation++;
      _audio.stop().catchError((Object _) {});
      SpeechService().cancelListening().catchError((Object _) {});
      if (mounted) {
        setState(() {
          _playing = false;
          _recording = false;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _audio.dispose();
    SpeechService().cancelListening().catchError((Object _) {});
    _answer.dispose();
    super.dispose();
  }

  void _start() {
    setState(() {
      _stage = _AssessmentStage.vocabulary;
      _index = 0;
      _vocabularyAnswers.clear();
      _listeningScores.clear();
      _speakingScore = null;
      _selected = null;
      _checked = false;
      _result = null;
      _saved = false;
      _error = null;
      _spoken = '';
      _answer.clear();
    });
  }

  Future<void> _listen(String sentence, {bool slow = false}) async {
    if (_playing || _recording) return;
    final generation = ++_generation;
    setState(() {
      _playing = true;
      _error = null;
    });
    try {
      await _audio.speak(sentence, slow: slow);
      if (mounted && generation == _generation) setState(() => _heard = true);
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _error =
              'Chưa phát được tiếng Anh. Kiểm tra âm lượng hoặc giọng đọc trên thiết bị rồi thử lại.',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _playing = false);
      }
    }
  }

  void _checkVocabulary() {
    if (_selected == null || _checked) return;
    setState(() {
      _vocabularyAnswers.add(_selected == _questions[_index].answer);
      _checked = true;
    });
  }

  void _nextVocabulary() {
    setState(() {
      _selected = null;
      _checked = false;
      if (_index + 1 < _questions.length) {
        _index++;
      } else {
        _stage = _AssessmentStage.listening;
        _index = 0;
        _heard = false;
      }
    });
  }

  void _checkListening() {
    if (!_heard || _answer.text.trim().isEmpty || _checked) return;
    final comparison = PracticeContent.compare(
      _listening[_index],
      _answer.text,
    );
    setState(() {
      _comparison = comparison;
      _listeningScores.add(comparison.score);
      _checked = true;
    });
  }

  void _skipListening() {
    _generation++;
    _audio.stop().catchError((Object _) {});
    setState(() {
      _playing = false;
      _listeningScores.add(null);
      _listeningSkipped = true;
      _checked = true;
      _comparison = null;
    });
  }

  void _nextListening() {
    setState(() {
      _heard = false;
      _checked = false;
      _comparison = null;
      _listeningSkipped = false;
      _answer.clear();
      _error = null;
      if (_index < 2) {
        _index++;
      } else {
        _stage = _AssessmentStage.speaking;
        _index = 0;
      }
    });
  }

  Future<void> _toggleMic() async {
    if (_playing) return;
    if (_recording) {
      await SpeechService().stopListening();
      if (mounted && _recording) _finishSpeech(_spoken);
      return;
    }
    final generation = ++_generation;
    setState(() {
      _recording = true;
      _error = null;
      _spoken = '';
      _speakingScore = null;
    });
    await _audio.stop().catchError((Object _) {});
    if (!mounted || generation != _generation) return;
    try {
      final started = await SpeechService().startListening(
        preferredLocalePrefix: 'en',
        listenFor: const Duration(seconds: 18),
        onResult: (words, finalResult) {
          if (!mounted || !_recording || generation != _generation) return;
          setState(() => _spoken = words);
          if (finalResult) _finishSpeech(words);
        },
        onStatus: (status) {
          if (!mounted || !_recording || generation != _generation) return;
          if (status == 'done' || status == 'notListening') {
            _finishSpeech(_spoken);
          }
        },
        onError: (_) {
          if (!mounted || generation != _generation) return;
          setState(() {
            _recording = false;
            _error =
                'Chưa nhận được giọng nói. Kiểm tra quyền micro và thử lại. Bạn có thể xem kết quả từng phần mà chưa lưu mức độ.';
          });
        },
      );
      if (!started && mounted && generation == _generation) {
        setState(() {
          _recording = false;
          _error =
              'Thiết bị chưa nhận được micro. Bài từ vựng và nghe vẫn được giữ trong lượt này.';
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _recording = false;
          _error =
              'Không mở được micro. Bạn có thể thử lại hoặc xem kết quả từng phần.';
        });
      }
    }
  }

  void _finishSpeech(String transcript) {
    if (!_recording) return;
    final cleaned = transcript.trim();
    setState(() {
      _recording = false;
      _spoken = cleaned;
      if (cleaned.isEmpty) {
        _error =
            'Chưa nhận được lời nói. Hãy bấm micro và đọc lại; chưa có điểm nói.';
        _speakingScore = null;
      } else {
        _speakingScore = PracticeContent.compare(_speechTarget, cleaned).score;
        _error = null;
      }
    });
  }

  Future<void> _finish() async {
    _generation++;
    await _audio.stop().catchError((Object _) {});
    await SpeechService().cancelListening().catchError((Object _) {});
    if (!mounted) return;
    setState(() {
      _stage = _AssessmentStage.result;
      _recording = false;
      _playing = false;
      _error = null;
    });
    if (_listeningScore != null && _speakingScore != null) {
      _result ??= SkillAssessment(
        id: 'assessment_${DateTime.now().microsecondsSinceEpoch}',
        completedAt: DateTime.now(),
        isWeekly: widget.weekly,
        vocabularyScore: _vocabularyScore,
        listeningScore: _listeningScore!,
        speakingScore: _speakingScore!,
      );
      await _save();
    }
  }

  Future<void> _save() async {
    if (_result == null || _saving || _saved) return;
    setState(() => _saving = true);
    try {
      if (_scope != await AuthService.getUserStoragePrefix()) {
        throw StateError('Account changed');
      }
      if (!mounted) return;
      await ref
          .read(learningProgressProvider.notifier)
          .saveAssessment(_result!);
      if (mounted) {
        setState(() {
          _saved = true;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'Chưa lưu được kết quả. Hãy thử lại trước khi rời bài.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _button(
    String text,
    VoidCallback? action, {
    IconData icon = Icons.arrow_forward_rounded,
  }) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
      onPressed: action,
      icon: Icon(icon),
      label: Text(text),
    ),
  );
  Widget _score(String label, int? score) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(score == null ? 'Chưa đo' : '$score%'),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: (score ?? 0) / 100,
          minHeight: 7,
          semanticsLabel: label,
          semanticsValue: score == null ? 'Chưa đo' : '$score phần trăm',
        ),
      ],
    ),
  );
  Widget _history(List<SkillAssessment> history) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 28),
      const Text(
        'Lịch sử đánh giá',
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      if (history.isEmpty)
        const Text(
          'Chưa có bài đánh giá hoàn chỉnh. Kết quả sẽ xuất hiện sau lần đầu bạn làm đủ ba phần.',
          style: TextStyle(
            fontSize: 15,
            height: 1.5,
            color: AppColors.textMedium,
          ),
        ),
      for (final result in history.reversed.take(8))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${result.completedAt.day}/${result.completedAt.month}/${result.completedAt.year} · ${result.isWeekly ? 'Kiểm tra tuần' : 'Đầu vào'}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                '${result.level} gợi ý · Từ vựng ${result.vocabularyScore}% · Nghe ${result.listeningScore}% · Nói ${result.speakingScore}%',
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: AppColors.textMedium,
                ),
              ),
              const Divider(height: 24),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(learningProgressProvider).assessments;
    final previous = history.where((a) => a.id != _result?.id).toList();
    final latest = previous.isEmpty ? null : previous.last;
    final taskNumber = switch (_stage) {
      _AssessmentStage.vocabulary => _index + 1,
      _AssessmentStage.listening => 9 + _index,
      _AssessmentStage.speaking => 12,
      _ => 0,
    };
    return PracticePage(
      title: widget.weekly ? 'Đánh giá hằng tuần' : 'Đánh giá đầu vào',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const LinearProgressIndicator()
          else if (_stage == _AssessmentStage.intro) ...[
            PracticeHeading(
              widget.weekly
                  ? 'Bạn đã tiến bộ ra sao?'
                  : 'Bắt đầu từ mức phù hợp',
              '8 câu từ vựng và ngữ pháp, 3 câu nghe, 1 câu nói. Khoảng 5–8 phút; nội dung trải từ cơ bản đến nâng cao.',
            ),
            const PracticeNotice(
              'Kết quả chỉ gợi ý độ khó luyện tập A1–B2, không thay thế bài thi chuẩn hóa. Phần nói đo mức khớp lời nhận dạng với câu mẫu, chưa đánh giá âm vị.',
            ),
            if (widget.weekly && latest != null)
              Text(
                'Lần gần nhất: ${latest.completedAt.day}/${latest.completedAt.month} · ${latest.overallScore}%. Bạn có thể kiểm tra lại sau khoảng 7 ngày.',
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: AppColors.textMedium,
                ),
              ),
            const SizedBox(height: 20),
            _button('Bắt đầu đánh giá', _start, icon: Icons.insights_rounded),
            _history(history),
          ] else if (_stage == _AssessmentStage.result) ...[
            PracticeHeading(
              _result == null
                  ? 'Kết quả từng phần'
                  : 'Độ khó gợi ý: ${_result!.level}',
              _result == null
                  ? 'Có phần chưa được đo nên app chưa lưu mức độ hoặc điều chỉnh độ khó.'
                  : 'Dùng kết quả này để chọn bài luyện tiếp theo. Đây là ước lượng từ một bài kiểm tra ngắn.',
            ),
            _score('Từ vựng và ngữ pháp', _vocabularyScore),
            _score('Nghe và viết lại', _listeningScore),
            _score('Nói theo câu mẫu', _speakingScore),
            const SizedBox(height: 20),
            if (_result != null) ...[
              PracticeNotice(
                'Ưu tiên luyện: ${_result!.weakestSkill.toLowerCase()}.${latest == null ? '' : ' Điểm trung bình ${_result!.overallScore >= latest.overallScore ? 'tăng' : 'giảm'} ${(_result!.overallScore - latest.overallScore).abs()} điểm so với lần trước.'}',
              ),
              if (_saving) const LinearProgressIndicator(),
              if (_saved)
                const PracticeNotice(
                  'Đã lưu kết quả. Bài nghe tiếp theo sẽ gợi ý độ khó theo lần đánh giá này.',
                ),
              if (_error != null) PracticeNotice(_error!, error: true),
              if (!_saved && !_saving)
                _button(
                  'Thử lưu lại kết quả',
                  _save,
                  icon: Icons.save_outlined,
                ),
            ] else ...[
              const PracticeNotice(
                'Bạn có thể tiếp tục phần còn thiếu ngay trong lượt này. Phần đã làm vẫn được giữ khi bạn còn ở màn hình này.',
              ),
              if (_listeningScore == null)
                _button(
                  'Làm lại phần nghe',
                  () => setState(() {
                    _listeningScores.clear();
                    _index = 0;
                    _stage = _AssessmentStage.listening;
                    _heard = false;
                    _checked = false;
                    _listeningSkipped = false;
                    _answer.clear();
                  }),
                  icon: Icons.headphones_rounded,
                )
              else
                _button(
                  'Thử lại phần nói',
                  () => setState(() {
                    _stage = _AssessmentStage.speaking;
                    _error = null;
                  }),
                  icon: Icons.mic_none_rounded,
                ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 52),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text('Về khu luyện tập'),
              ),
            ),
            _history(history),
          ] else ...[
            Text(
              'Bài $taskNumber / 12',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.green,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: (taskNumber - 1) / 12,
              minHeight: 6,
              semanticsLabel: 'Tiến độ đánh giá',
            ),
            const SizedBox(height: 24),
            if (_stage == _AssessmentStage.vocabulary) ...[
              Text(
                _questions[_index].prompt,
                style: const TextStyle(
                  fontSize: 23,
                  height: 1.45,
                  fontWeight: FontWeight.w700,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 24),
              for (var i = 0; i < _questions[_index].options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 56),
                        padding: const EdgeInsets.all(16),
                        backgroundColor: _selected == i
                            ? AppColors.greenLight
                            : AppColors.surface,
                        side: BorderSide(
                          color: _selected == i
                              ? AppColors.green
                              : AppColors.cardBorder,
                        ),
                      ),
                      onPressed: _checked
                          ? null
                          : () => setState(() => _selected = i),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _questions[_index].options[i],
                          style: const TextStyle(
                            fontSize: 17,
                            color: AppColors.textDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_checked)
                PracticeNotice(
                  _vocabularyAnswers.last
                      ? 'Đúng rồi.'
                      : 'Đáp án: ${_questions[_index].options[_questions[_index].answer]}',
                  error: !_vocabularyAnswers.last,
                ),
              _button(
                _checked ? 'Câu tiếp theo' : 'Kiểm tra đáp án',
                _checked
                    ? _nextVocabulary
                    : _selected == null
                    ? null
                    : _checkVocabulary,
                icon: _checked
                    ? Icons.arrow_forward_rounded
                    : Icons.check_rounded,
              ),
            ] else if (_stage == _AssessmentStage.listening) ...[
              const Text(
                'Nghe rồi viết lại',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Câu nghe sẽ dài dần. Không phân biệt chữ hoa và dấu câu.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: AppColors.textMedium,
                ),
              ),
              const SizedBox(height: 24),
              _button(
                _playing
                    ? 'Đang đọc…'
                    : _heard
                    ? 'Nghe lại'
                    : 'Nghe câu',
                _playing ? null : () => _listen(_listening[_index]),
                icon: Icons.volume_up_outlined,
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _answer,
                minLines: 3,
                maxLines: 6,
                enabled: _heard && !_checked,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Viết lại câu bạn nghe',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 20),
              if (_checked) ...[
                PracticeNotice(
                  _listeningSkipped
                      ? 'Đã bỏ qua. Phần nghe chưa có điểm đầy đủ.'
                      : 'Độ khớp: ${_comparison!.score}%',
                ),
                SelectableText(
                  _listening[_index],
                  style: const TextStyle(
                    fontSize: 19,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),
                _button('Tiếp tục bài đánh giá', _nextListening),
              ] else ...[
                _button(
                  'Kiểm tra câu nghe',
                  !_playing && _heard && _answer.text.trim().isNotEmpty
                      ? _checkListening
                      : null,
                  icon: Icons.check_rounded,
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _playing ? null : _skipListening,
                  child: const Text('Không nghe được · Bỏ qua không tính điểm'),
                ),
              ],
            ] else ...[
              const PracticeHeading(
                'Đọc câu này thành tiếng',
                'Bấm micro và đọc rõ cả câu. App so lời nhận dạng với câu mẫu; không suy ra điểm từ việc bấm nút.',
              ),
              Text(
                _speechTarget,
                style: const TextStyle(
                  fontSize: 23,
                  height: 1.6,
                  fontWeight: FontWeight.w700,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _playing || _recording
                    ? null
                    : () => _listen(_speechTarget),
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('Nghe mẫu'),
              ),
              const SizedBox(height: 20),
              _button(
                _recording
                    ? 'Dừng và nhận kết quả'
                    : _speakingScore == null
                    ? 'Bắt đầu nói'
                    : 'Nói lại câu mẫu',
                _playing ? null : _toggleMic,
                icon: _recording ? Icons.stop_rounded : Icons.mic_none_rounded,
              ),
              if (_spoken.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text(
                  'Lời được nhận dạng',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  _spoken,
                  style: const TextStyle(fontSize: 17, height: 1.5),
                ),
              ],
              if (_speakingScore != null) ...[
                const SizedBox(height: 16),
                PracticeNotice('Độ khớp lời nói: $_speakingScore%.'),
              ],
              const SizedBox(height: 20),
              _button(
                'Xem và lưu kết quả',
                _recording || _playing || _speakingScore == null
                    ? null
                    : _finish,
                icon: Icons.done_rounded,
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _recording || _playing ? null : _finish,
                child: const Text('Xem kết quả từng phần · Chưa lưu mức độ'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              PracticeNotice(_error!, error: true),
            ],
          ],
        ],
      ),
    );
  }
}
