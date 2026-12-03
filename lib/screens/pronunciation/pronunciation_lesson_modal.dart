import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/duo_progress_bar.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../core/widgets/tap_translate_text.dart';
import '../../models/pronunciation_result.dart';
import '../../models/curriculum_model.dart';
import '../../models/vocab_word.dart';
import '../../providers/user_stats_provider.dart';
import '../../providers/curriculum_provider.dart';
import '../../providers/learning_progress_provider.dart';
import '../../services/audio_service.dart';
import '../../services/curriculum_generator_service.dart';
import '../../services/dictionary_service.dart';
import '../../services/speech_service.dart';

enum _TaskKind { vocabQuiz, sentenceBuilder, pronunciation }

class _LessonTask {
  final _TaskKind kind;
  final VocabWord vocabWord;
  final PronunciationSentenceTarget sentenceTarget;
  final bool isRetry;

  const _LessonTask({
    required this.kind,
    required this.vocabWord,
    required this.sentenceTarget,
    this.isRetry = false,
  });

  _LessonTask asRetry() => _LessonTask(
    kind: kind,
    vocabWord: vocabWord,
    sentenceTarget: sentenceTarget,
    isRetry: true,
  );
}

class PronunciationLessonModal extends ConsumerStatefulWidget {
  final String lessonId;
  final String lessonTitle;
  final CurriculumNode? node;

  const PronunciationLessonModal({
    super.key,
    required this.lessonId,
    required this.lessonTitle,
    this.node,
  });

  @override
  ConsumerState<PronunciationLessonModal> createState() =>
      _PronunciationLessonModalState();
}

class _PronunciationLessonModalState
    extends ConsumerState<PronunciationLessonModal>
    with SingleTickerProviderStateMixin {
  final List<_LessonTask> _taskQueue = [];
  int _taskIndex = 0;
  bool _isRecording = false;
  bool _pronunciationAttempted = false;
  bool _pronunciationPassed = false;
  bool _hasMicHardwareError = false;
  bool _outOfHeartsShown = false;
  WordScore? _selectedWord;
  late AnimationController _micPulseController;
  late Animation<double> _micPulseAnimation;

  late CurriculumNode _resolvedNode;
  late PronunciationResult _assessment;
  String _sentenceTranslation = '';
  String _liveSpokenText = '';
  String? _speechError;

  // Stage 0: Vocab Quiz state
  late VocabWord _quizWord;
  late List<String> _quizOptions;
  String? _selectedQuizOption;
  bool _quizChecked = false;
  bool _quizCorrect = false;

  // Stage 1: Sentence Builder state
  late List<String> _targetWords;
  late List<String> _wordBank;
  final List<int> _pickedBankIndices = [];
  bool _builderChecked = false;
  bool _builderCorrect = false;

  _LessonTask get _currentTask => _taskQueue[_taskIndex];

  @override
  void initState() {
    super.initState();
    _micPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    _micPulseAnimation = Tween<double>(begin: 1.0, end: 1.25).animate(
      CurvedAnimation(parent: _micPulseController, curve: Curves.easeInOut),
    );

    _initLessonData();
  }

  void _initLessonData() {
    // Resolve node from widget, provider, or fallback curriculum so exercises are always lesson-specific
    CurriculumNode? node = widget.node;
    if (node == null ||
        node.pronunciationSentences.isEmpty ||
        node.vocabList.isEmpty) {
      final fallback = CurriculumGeneratorService.getFallbackCurriculum(
        CurriculumGeneratorService.defaultSurvey,
      );
      for (final u in fallback.units) {
        for (final n in u.nodes) {
          if (n.id == widget.lessonId) {
            node = n;
            break;
          }
        }
      }
      node ??= fallback.units.first.nodes.first;
    }
    _resolvedNode = node;

    final ps = _resolvedNode.pronunciationSentences.isNotEmpty
        ? _resolvedNode.pronunciationSentences.first
        : PronunciationSentenceTarget(
            sentence: 'Hello team, let us review our daily tasks together',
            ipa: '/həˈləʊ tiːm let ʌs rɪˈvjuː ˈaʊər ˈdeɪ.li tɑːsks/',
            translation:
                'Chào cả nhóm, hãy cùng xem lại công việc hàng ngày nhé',
            tip: 'Phát âm rõ âm /v/ trong "review" và nhấn vào từ "daily".',
          );

    final rawWords = ps.sentence.trim().split(RegExp(r'\s+'));
    int focusIdx = 0;
    for (int i = 0; i < rawWords.length; i++) {
      if (rawWords[i].length > rawWords[focusIdx].length) {
        focusIdx = i;
      }
    }

    final quizWord = _resolvedNode.vocabList.isNotEmpty
        ? _resolvedNode.vocabList.first
        : VocabWord(
            id: '${widget.lessonId}_q',
            word: rawWords.isNotEmpty ? rawWords[focusIdx] : 'Practice',
            partOfSpeech: 'noun',
            ipa: ps.ipa,
            meaning: 'Từ khóa giao tiếp trọng tâm',
            exampleSentence: ps.sentence,
            exampleTranslation: ps.translation,
          );

    _taskQueue
      ..clear()
      ..add(
        _LessonTask(
          kind: _TaskKind.vocabQuiz,
          vocabWord: quizWord,
          sentenceTarget: ps,
        ),
      )
      ..add(
        _LessonTask(
          kind: _TaskKind.sentenceBuilder,
          vocabWord: quizWord,
          sentenceTarget: ps,
        ),
      )
      ..add(
        _LessonTask(
          kind: _TaskKind.pronunciation,
          vocabWord: quizWord,
          sentenceTarget: ps,
        ),
      );
    _taskIndex = 0;
    _outOfHeartsShown = false;

    _prepareCurrentTask(ps, quizWord);
  }

  void _prepareCurrentTask(PronunciationSentenceTarget ps, VocabWord quizWord) {
    _sentenceTranslation = ps.translation;
    _pronunciationAttempted = false;
    _pronunciationPassed = false;
    _hasMicHardwareError = false;
    _speechError = null;
    _liveSpokenText = '';

    final rawWords = ps.sentence.trim().split(RegExp(r'\s+'));
    int focusIdx = 0;
    for (int i = 0; i < rawWords.length; i++) {
      if (rawWords[i].length > rawWords[focusIdx].length) {
        focusIdx = i;
      }
    }

    // Start ungraded before user speaks so no fake 86% / 94% / 68% scores appear prematurely
    final wordsList = <WordScore>[];
    for (int i = 0; i < rawWords.length; i++) {
      final w = rawWords[i];
      wordsList.add(
        WordScore(
          word: w,
          score: 0,
          status: 'pending',
          ipa: (i == focusIdx && ps.ipa.isNotEmpty)
              ? ps.ipa
              : '/${w.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '')}/',
          tip: i == focusIdx ? ps.tip : null,
        ),
      );
    }

    _assessment = PronunciationResult(
      targetSentence: ps.sentence,
      overallScore: 0,
      cadenceWpm: 0,
      mainTip: ps.tip,
      words: wordsList,
    );

    _selectedWord = _assessment.words.isNotEmpty
        ? _assessment.words.first
        : null;

    // Vocab Quiz prep: keep meanings short and direct without long explanations
    _quizWord = quizWord;
    final cleanTargetMeaning = DictionaryService.conciseMeaning(
      _quizWord.meaning,
    );
    final distractorPool = _collectDistractorMeanings(cleanTargetMeaning);
    _quizOptions = [cleanTargetMeaning, ...distractorPool.take(3)]..shuffle();
    _selectedQuizOption = null;
    _quizChecked = false;
    _quizCorrect = false;

    // Sentence Builder prep
    _targetWords = ps.sentence.trim().split(RegExp(r'\s+'));
    _wordBank = List<String>.from(_targetWords)..shuffle();
    if (_wordBank.length >= 3 &&
        _wordBank.join(' ') == _targetWords.join(' ')) {
      final first = _wordBank.removeAt(0);
      _wordBank.add(first);
    }
    _pickedBankIndices.clear();
    _builderChecked = false;
    _builderCorrect = false;

    // Pronunciation prep
    _isRecording = false;
    _pronunciationAttempted = false;
    _pronunciationPassed = true;
    _hasMicHardwareError = false;
    _liveSpokenText = '';
    _speechError = null;
  }

  List<String> _collectDistractorMeanings(String excludeMeaning) {
    final pool = <String>[];
    final currentCurriculum = ref.read(curriculumProvider);
    final units =
        currentCurriculum?.units ??
        CurriculumGeneratorService.getFallbackCurriculum(
          CurriculumGeneratorService.defaultSurvey,
        ).units;

    for (final u in units) {
      for (final n in u.nodes) {
        for (final v in n.vocabList) {
          final m = DictionaryService.conciseMeaning(v.meaning);
          if (m.isNotEmpty && m != excludeMeaning && !pool.contains(m)) {
            pool.add(m);
          }
        }
      }
    }

    const backups = [
      'Đặt bàn',
      'Thẻ lên máy bay',
      'Xung đột mã nguồn',
      'Lịch họp đầu tuần',
    ];
    for (final b in backups) {
      if (b != excludeMeaning && !pool.contains(b)) pool.add(b);
    }
    pool.shuffle();
    return pool;
  }

  @override
  void dispose() {
    _micPulseController.dispose();
    SpeechService().cancelListening();
    AudioService().stop();
    super.dispose();
  }

  void _handleWrongAnswer() {
    AudioService().playErrorTone();
    ref.read(userStatsProvider.notifier).loseHeart();
    _taskQueue.add(_currentTask.asRetry());

    final heartsLeft = ref.read(userStatsProvider).hearts;
    if (heartsLeft <= 0) {
      _showOutOfHeartsSheet();
    }
  }

  void _rememberMistake(String source, String original, String corrected, String explanation) {
    ref.read(learningProgressProvider.notifier).addMistake(
      source: source, original: original, corrected: corrected, explanation: explanation,
    ).catchError((Object _) { /* The notebook exposes the storage error. */ });
  }

  void _advanceToNextTask() {
    if (ref.read(userStatsProvider).hearts <= 0) {
      _showOutOfHeartsSheet();
      return;
    }

    if (_taskIndex + 1 < _taskQueue.length) {
      setState(() {
        _taskIndex++;
        _prepareCurrentTask(
          _currentTask.sentenceTarget,
          _currentTask.vocabWord,
        );
      });
    } else {
      _finishLesson();
    }
  }

  void _checkQuiz() {
    if (_selectedQuizOption == null) return;
    HapticFeedback.mediumImpact();
    final correctAnswer = DictionaryService.conciseMeaning(_quizWord.meaning);
    final isRight = _selectedQuizOption == correctAnswer;
    setState(() {
      _quizChecked = true;
      _quizCorrect = isRight;
    });
    if (isRight) {
      AudioService().playSuccessChime();
      AudioService().speakWord(_quizWord.word);
    } else {
      _rememberMistake('Từ vựng', '${_quizWord.word}: $_selectedQuizOption', '${_quizWord.word}: $correctAnswer', 'Nghĩa của ${_quizWord.word}: $correctAnswer.');
      _handleWrongAnswer();
    }
  }

  void _checkBuilder() {
    if (_pickedBankIndices.isEmpty) return;
    HapticFeedback.mediumImpact();
    final built = _pickedBankIndices
        .map((idx) => _wordBank[idx])
        .join(' ')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .trim();
    final target = _targetWords
        .join(' ')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .trim();

    final isRight = built == target;
    setState(() {
      _builderChecked = true;
      _builderCorrect = isRight;
    });
    if (isRight) {
      AudioService().playSuccessChime();
      AudioService().speak(_assessment.targetSentence);
    } else {
      _rememberMistake('Sắp xếp câu', _pickedBankIndices.map((idx) => _wordBank[idx]).join(' '), _assessment.targetSentence, 'Chú ý thứ tự từ. $_sentenceTranslation');
      _handleWrongAnswer();
    }
  }

  Future<void> _toggleRecord() async {
    HapticFeedback.heavyImpact();
    if (!_isRecording) {
      setState(() {
        _isRecording = true;
        _liveSpokenText = '';
        _speechError = null;
        _hasMicHardwareError = false;
      });
      await AudioService().stop();

      final started = await SpeechService().startListening(
        preferredLocalePrefix: 'en',
        onResult: (recognizedWords, isFinal) {
          if (!mounted) return;
          setState(() {
            _liveSpokenText = recognizedWords;
          });
          if (isFinal && recognizedWords.trim().isNotEmpty) {
            _finishRecordingWithText(recognizedWords);
          }
        },
        onStatus: (status) {
          if (!mounted) return;
          if ((status == 'done' || status == 'notListening') && _isRecording) {
            _finishRecordingWithText(_liveSpokenText);
          }
        },
        onError: (err) {
          if (!mounted) return;
          setState(() {
            _isRecording = false;
            _hasMicHardwareError = true;
            _speechError =
                'Không nhận được giọng nói ($err). Hãy bấm micro và thử nói lại nhé!';
          });
          AudioService().playErrorTone();
        },
      );

      if (!started && mounted) {
        setState(() {
          _isRecording = false;
          _hasMicHardwareError = true;
          _speechError =
              'Chưa bật quyền Micro hoặc thiết bị chưa hỗ trợ nhận diện giọng nói.';
        });
        AudioService().playErrorTone();
      }
    } else {
      setState(() => _speechError = null);
      if (_liveSpokenText.trim().isEmpty) {
        setState(() => _liveSpokenText = '⏳ Đang phân tích giọng nói...');
      }
      await SpeechService().stopListening();
      if (mounted && _isRecording) {
        final finalSpoken = _liveSpokenText == '⏳ Đang phân tích giọng nói...'
            ? ''
            : _liveSpokenText;
        _finishRecordingWithText(finalSpoken);
      }
    }
  }

  void _finishRecordingWithText(String spoken) {
    if (!_isRecording) return;
    final res = SpeechService.evaluateSpokenSentence(
      targetSentence: _assessment.targetSentence,
      spokenText: spoken,
      defaultTip: _assessment.mainTip,
    );
    final passed = res.overallScore >= 55;
    setState(() {
      _isRecording = false;
      _pronunciationAttempted = true;
      _pronunciationPassed = passed;
      _liveSpokenText = spoken;
      _assessment = res;
      _selectedWord = res.words.isNotEmpty
          ? res.words.firstWhere(
              (w) => w.status != 'green',
              orElse: () => res.words.first,
            )
          : null;
      if (spoken.trim().isEmpty) {
        _speechError =
            'Chưa nghe rõ giọng nói của bạn (0%). Mất 1 Tim ❤️ — hãy nói to gần micro để thử lại!';
      } else if (!passed) {
        _speechError =
            'Phát âm đạt ${res.overallScore}% (cần >= 55%). Mất 1 Tim ❤️ — hãy nói lại câu chuẩn hơn nhé!';
      } else {
        _speechError = null;
      }
    });

    if (passed) {
      AudioService().playSuccessChime();
    } else {
      if (spoken.trim().isNotEmpty) {
        _rememberMistake('Luyện nói', spoken, _assessment.targetSentence, 'Đối chiếu lời nhận dạng với câu mẫu. ${res.mainTip}');
      }
      AudioService().playErrorTone();
      ref.read(userStatsProvider.notifier).loseHeart();
      if (ref.read(userStatsProvider).hearts <= 0) {
        _showOutOfHeartsSheet();
      }
    }
  }

  void _handlePronunciationPrimaryAction() {
    if (ref.read(userStatsProvider).hearts <= 0) {
      _showOutOfHeartsSheet();
      return;
    }

    if (_taskIndex + 1 < _taskQueue.length &&
        _pronunciationAttempted &&
        !_pronunciationPassed &&
        !_hasMicHardwareError) {
      // Defer failed pronunciation retry to the end of the queue and continue retries
      _taskQueue.add(_currentTask.asRetry());
      _advanceToNextTask();
      return;
    }

    if (_taskIndex + 1 >= _taskQueue.length &&
        !_pronunciationAttempted &&
        !_hasMicHardwareError) {
      AudioService().playTapPop();
      setState(() {
        _speechError =
            'Hãy bấm Micro ở trên và đọc to câu giao tiếp để AI chấm điểm độ chính xác trước khi hoàn thành nhé!';
      });
      return;
    }

    if (_pronunciationAttempted &&
        !_pronunciationPassed &&
        !_hasMicHardwareError) {
      AudioService().playErrorTone();
      setState(() {
        _speechError = 'Bạn cần nói đạt >= 55% trước khi qua phần học này!';
      });
      return;
    }

    _advanceToNextTask();
  }

  void _showOutOfHeartsSheet() {
    if (_outOfHeartsShown || !mounted) return;
    _outOfHeartsShown = true;

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CapyMascotWidget(
                    state: MascotState.encouraging,
                    size: 92,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Hết Tim Rồi! 💔',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: AppColors.redShadow,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Bạn đã dùng hết 5/5 tim nên phần "${widget.lessonTitle}" chưa thể vượt qua. Đừng nản nhé, hãy hồi tim để làm lại hoặc quay về bản đồ!',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMedium,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  if (ref.read(userStatsProvider).gems >= 20) ...[
                    DuoButton(
                      text: '💎 DÙNG 20 GEMS HỒI 5 TIM & LÀM TIẾP',
                      variant: DuoButtonVariant.blue,
                      onPressed: () {
                        ref.read(userStatsProvider.notifier).addGems(-20);
                        ref.read(userStatsProvider.notifier).refillHearts();
                        setState(() => _outOfHeartsShown = false);
                        Navigator.of(ctx).pop();
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  DuoButton(
                    text: 'QUAY VỀ BẢN ĐỒ (CHƯA QUA BÀI)',
                    variant: DuoButtonVariant.red,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _finishLesson() {
    if (ref.read(userStatsProvider).hearts <= 0) {
      _showOutOfHeartsSheet();
      return;
    }
    HapticFeedback.mediumImpact();
    AudioService().playCelebrationFanfare();
    ref
        .read(curriculumProvider.notifier)
        .markNodeCompleted(
          widget.lessonId,
          gemsEarned: _resolvedNode.type == 'checkpoint' ? 40 : 20,
          xpEarned: _resolvedNode.type == 'checkpoint' ? 30 : 15,
        );

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildCelebrationSheet(ctx),
    );
  }

  Widget _buildCelebrationSheet(BuildContext ctx) {
    final isCheckpoint = _resolvedNode.type == 'checkpoint';
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(ctx).size.height * 0.85,
      ),
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CapyMascotWidget(state: MascotState.celebrating, size: 110),
              const SizedBox(height: 16),
              Text(
                isCheckpoint
                    ? 'Vượt Trạm Xuất Sắc! 🏆'
                    : 'Hoàn Thành Bài Học! 🎉',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: AppColors.greenShadow,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Đã mở khóa chặng tiếp theo • Độ chuẩn phát âm: ${_assessment.overallScore}%',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMedium,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildRewardPill(
                    Icons.diamond_rounded,
                    isCheckpoint ? '+40 Gems' : '+20 Gems',
                    AppColors.blue,
                  ),
                  const SizedBox(width: 14),
                  _buildRewardPill(
                    Icons.bolt_rounded,
                    isCheckpoint ? '+30 XP' : '+15 XP',
                    AppColors.orange,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              DuoButton(
                text: 'TIẾP TỤC HÀNH TRÌNH',
                variant: DuoButtonVariant.primaryGreen,
                onPressed: () {
                  Navigator.of(ctx).pop(); // Close sheet
                  Navigator.of(context).pop(); // Close lesson modal back to Map
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRewardPill(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: 1),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'CapySans',
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userStats = ref.watch(userStatsProvider);
    final totalTasks = _taskQueue.isEmpty ? 3 : _taskQueue.length;
    final progressValue = (_taskIndex + 1) / totalTasks;

    return FocusFrame(
      maxWidth: 760,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              // 1. Top Header with Close 'X', Dynamic Stage Progress Bar, Hearts
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.cardBorder,
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          color: AppColors.textMedium,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DuoProgressBar(
                        progress: progressValue,
                        height: 12,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.favorite_rounded,
                          color: AppColors.red,
                          size: 20,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${userStats.hearts}/${userStats.maxHearts}',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: AppColors.red,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Lesson Title Badge & Retry Indicator
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.purpleLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.lessonTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: AppColors.purple,
                          ),
                        ),
                      ),
                    ),
                    if (_currentTask.isRetry) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF0D4),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.orange,
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          '🔁 LÀM LẠI CÂU SAI',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: AppColors.orangeShadow,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      'Chặng ${_taskIndex + 1}/$totalTasks',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMedium,
                      ),
                    ),
                  ],
                ),
              ),

              // Body Content per Stage
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  child: _currentTask.kind == _TaskKind.vocabQuiz
                      ? _buildVocabQuizStage()
                      : _currentTask.kind == _TaskKind.sentenceBuilder
                      ? _buildSentenceBuilderStage()
                      : _buildPronunciationStage(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // STAGE 0: VOCABULARY QUIZ
  // =========================================================================
  Widget _buildVocabQuizStage() {
    return Column(
      key: ValueKey('stage_vocab_$_taskIndex'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chọn nghĩa đúng của từ vựng sau:',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 14),
                DuoCard(
                  padding: const EdgeInsets.all(16),
                  borderColor: AppColors.blueLight,
                  shadowColor: AppColors.cardShadow,
                  child: Row(
                    children: [
                      const CapyMascotWidget(
                        state: MascotState.idle,
                        size: 58,
                        animate: false,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TapTranslateText(
                              _quizWord.word,
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textDark,
                              ),
                              knownWordMeanings: {
                                _quizWord.word.toLowerCase():
                                    DictionaryService.conciseMeaning(
                                      _quizWord.meaning,
                                    ),
                              },
                            ),
                            Text(
                              '(${_quizWord.partOfSpeech})  ${_quizWord.ipa}',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.purple,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TapTranslateText(
                              '"${_quizWord.exampleSentence}"',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: AppColors.textMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          AudioService().speakWord(_quizWord.word);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.blueLight,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.blue,
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.volume_up_rounded,
                            color: AppColors.blue,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                for (final option in _quizOptions) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildQuizOptionCard(option),
                  ),
                ],
              ],
            ),
          ),
        ),
        _buildStage0Footer(),
      ],
    );
  }

  Widget _buildQuizOptionCard(String option) {
    final isSelected = _selectedQuizOption == option;
    Color bg = Colors.white;
    Color border = AppColors.cardBorder;
    Color shadow = AppColors.cardShadow;
    Color textColor = AppColors.textDark;

    final correctAnswer = DictionaryService.conciseMeaning(_quizWord.meaning);
    if (_quizChecked) {
      if (option == correctAnswer) {
        bg = AppColors.greenLight;
        border = AppColors.green;
        shadow = AppColors.greenShadow;
        textColor = AppColors.greenShadow;
      } else if (isSelected && !_quizCorrect) {
        bg = AppColors.redLight;
        border = AppColors.red;
        shadow = AppColors.redShadow;
        textColor = AppColors.redShadow;
      }
    } else if (isSelected) {
      bg = AppColors.blueLight;
      border = AppColors.blue;
      shadow = AppColors.blueShadow;
      textColor = AppColors.blue;
    }

    return GestureDetector(
      onTap: _quizChecked
          ? null
          : () {
              HapticFeedback.selectionClick();
              AudioService().playTapPop();
              setState(() => _selectedQuizOption = option);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: 1),
          boxShadow: [
            BoxShadow(color: shadow, offset: const Offset(0, 4), blurRadius: 0),
          ],
        ),
        child: Text(
          option,
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
      ),
    );
  }

  Widget _buildStage0Footer() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _quizChecked
            ? (_quizCorrect ? AppColors.greenLight : AppColors.redLight)
            : Colors.white,
        border: const Border(
          top: BorderSide(color: AppColors.cardBorder, width: 1.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_quizChecked) ...[
            Text(
              _quizCorrect
                  ? '✅ Chính xác! Làm tốt lắm!'
                  : '❌ Chưa đúng! Nghĩa đúng là: "${DictionaryService.conciseMeaning(_quizWord.meaning)}"\n🔁 Câu này sẽ được đảo về cuối để làm lại.',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                color: _quizCorrect
                    ? AppColors.greenShadow
                    : AppColors.redShadow,
              ),
            ),
            const SizedBox(height: 10),
          ],
          DuoButton(
            text: _quizChecked
                ? (_taskIndex + 1 < _taskQueue.length
                      ? 'TIẾP TỤC →'
                      : 'HOÀN THÀNH BÀI HỌC →')
                : 'KIỂM TRA',
            height: 50,
            fontSize: 16,
            variant: _quizChecked
                ? (_quizCorrect
                      ? DuoButtonVariant.primaryGreen
                      : DuoButtonVariant.red)
                : (_selectedQuizOption != null
                      ? DuoButtonVariant.primaryGreen
                      : DuoButtonVariant.secondaryWhite),
            onPressed: _quizChecked
                ? _advanceToNextTask
                : (_selectedQuizOption != null ? _checkQuiz : null),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // STAGE 1: SENTENCE BUILDER
  // =========================================================================
  Widget _buildSentenceBuilderStage() {
    return Column(
      key: ValueKey('stage_builder_$_taskIndex'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ghép các từ thành câu tiếng Anh hoàn chỉnh:',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 14),
                DuoCard(
                  padding: const EdgeInsets.all(14),
                  borderColor: AppColors.cardBorder,
                  shadowColor: AppColors.cardShadow,
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          AudioService().speak(
                            _assessment.targetSentence,
                            isSlow: true,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.blue,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [
                              BoxShadow(
                                color: AppColors.blueShadow,
                                offset: Offset(0, 3),
                                blurRadius: 0,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.volume_up_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _sentenceTranslation,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Answer Drop Zone
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 96),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _builderChecked
                          ? (_builderCorrect ? AppColors.green : AppColors.red)
                          : AppColors.cardBorder,
                      width: 2,
                    ),
                  ),
                  child: _pickedBankIndices.isEmpty
                      ? Center(
                          child: Text(
                            'Chạm vào các thẻ từ bên dưới để ghép câu...',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 13,
                              color: AppColors.textMedium,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (
                              int pos = 0;
                              pos < _pickedBankIndices.length;
                              pos++
                            )
                              _buildWordTile(
                                text: _wordBank[_pickedBankIndices[pos]],
                                isSelectedInAnswer: true,
                                onTap: _builderChecked
                                    ? null
                                    : () {
                                        HapticFeedback.lightImpact();
                                        AudioService().playTapPop();
                                        setState(
                                          () =>
                                              _pickedBankIndices.removeAt(pos),
                                        );
                                      },
                              ),
                          ],
                        ),
                ),

                const SizedBox(height: 24),

                // Word Bank Chips
                Center(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      for (int idx = 0; idx < _wordBank.length; idx++)
                        _buildWordTile(
                          text: _wordBank[idx],
                          isDisabledInBank: _pickedBankIndices.contains(idx),
                          onTap:
                              (_builderChecked ||
                                  _pickedBankIndices.contains(idx))
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  AudioService().playTapPop();
                                  setState(() => _pickedBankIndices.add(idx));
                                },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        _buildStage1Footer(),
      ],
    );
  }

  Widget _buildWordTile({
    required String text,
    bool isSelectedInAnswer = false,
    bool isDisabledInBank = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isDisabledInBank
              ? const Color(0xFFE5E5E5)
              : (isSelectedInAnswer ? AppColors.blueLight : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDisabledInBank
                ? const Color(0xFFE5E5E5)
                : (isSelectedInAnswer ? AppColors.blue : AppColors.cardBorder),
            width: 2,
          ),
          boxShadow: isDisabledInBank
              ? null
              : const [
                  BoxShadow(
                    color: AppColors.cardShadow,
                    offset: Offset(0, 3),
                    blurRadius: 0,
                  ),
                ],
        ),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: isDisabledInBank ? Colors.transparent : AppColors.textDark,
          ),
        ),
      ),
    );
  }

  Widget _buildStage1Footer() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _builderChecked
            ? (_builderCorrect ? AppColors.greenLight : AppColors.redLight)
            : Colors.white,
        border: const Border(
          top: BorderSide(color: AppColors.cardBorder, width: 1.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_builderChecked) ...[
            Text(
              _builderCorrect
                  ? '✅ Tuyệt vời! Câu cực kỳ chuẩn xác!'
                  : '💡 Câu đúng: "${_assessment.targetSentence}"\n🔁 Câu này sẽ được đảo về cuối để làm lại.',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: _builderCorrect
                    ? AppColors.greenShadow
                    : AppColors.redShadow,
              ),
            ),
            const SizedBox(height: 10),
          ],
          DuoButton(
            text: _builderChecked
                ? (_taskIndex + 1 < _taskQueue.length
                      ? 'TIẾP TỤC →'
                      : 'HOÀN THÀNH BÀI HỌC →')
                : 'KIỂM TRA',
            height: 50,
            fontSize: 16,
            variant: _builderChecked
                ? (_builderCorrect
                      ? DuoButtonVariant.primaryGreen
                      : DuoButtonVariant.red)
                : (_pickedBankIndices.isNotEmpty
                      ? DuoButtonVariant.primaryGreen
                      : DuoButtonVariant.secondaryWhite),
            onPressed: _builderChecked
                ? _advanceToNextTask
                : (_pickedBankIndices.isNotEmpty ? _checkBuilder : null),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // STAGE 2: AI PRONUNCIATION COACH (100% Dynamic per Lesson)
  // =========================================================================
  Widget _buildPronunciationStage() {
    final remainingRetries = _taskQueue.length - _taskIndex - 1;
    final blockedOnPronunciation =
        _pronunciationAttempted &&
        !_pronunciationPassed &&
        !_hasMicHardwareError;
    return Column(
      key: ValueKey('stage_pronounce_$_taskIndex'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header Row: Badge + Star Rating Score Pill
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.purpleLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'AI PRONUNCIATION',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: AppColors.purple,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Đọc to câu giao tiếp này:',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppColors.textDark,
                          ),
                        ),
                      ],
                    ),
                    DuoCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      borderRadius: 16,
                      borderColor: AppColors.cardBorder,
                      shadowColor: AppColors.cardShadow,
                      child: Column(
                        children: [
                          Row(
                            children: List.generate(3, (i) {
                              if (!_pronunciationAttempted) {
                                return const Icon(
                                  Icons.star_border_rounded,
                                  color: AppColors.textLight,
                                  size: 16,
                                );
                              }
                              final earnedStars = _assessment.overallScore >= 85
                                  ? 3
                                  : (_assessment.overallScore >= 55
                                        ? 2
                                        : (_assessment.overallScore > 0
                                              ? 1
                                              : 0));
                              return Icon(
                                i < earnedStars
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: i < earnedStars
                                    ? AppColors.yellow
                                    : AppColors.textLight,
                                size: 16,
                              );
                            }),
                          ),
                          Text(
                            _pronunciationAttempted
                                ? '${_assessment.overallScore}% Score'
                                : 'Chưa chấm',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: _pronunciationAttempted
                                  ? AppColors.textDark
                                  : AppColors.textMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 2. Sentence Evaluation Card
                DuoCard(
                  padding: const EdgeInsets.all(14),
                  borderRadius: 20,
                  borderColor: AppColors.cardBorder,
                  shadowColor: AppColors.cardShadow,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF7D6),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.yellow,
                                    width: 1.5,
                                  ),
                                ),
                                child: const Center(
                                  child: CapyMascotWidget(
                                    state: MascotState.encouraging,
                                    size: 40,
                                    animate: false,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Prof. Capy',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: AppColors.cardBorder,
                                  width: 1.5,
                                ),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 8,
                                children: _assessment.words
                                    .map((w) => _buildWordChunk(w))
                                    .toList(),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),
                      if (_sentenceTranslation.isNotEmpty)
                        Text(
                          '🇻🇳 $_sentenceTranslation',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textMedium,
                          ),
                        ),

                      const SizedBox(height: 8),

                      // Dynamic Phonetic transcription for tapped word
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _selectedWord?.ipa ?? '',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                          if (_selectedWord != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              _pronunciationAttempted
                                  ? '• ${_selectedWord!.word} (${_selectedWord!.score}%)'
                                  : '• ${_selectedWord!.word} (chạm từng từ để nghe & dịch)',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.purple,
                              ),
                            ),
                          ],
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Listen buttons using real AudioService TTS
                      Row(
                        children: [
                          Expanded(
                            child: DuoButton(
                              height: 42,
                              fontSize: 13,
                              variant: DuoButtonVariant.blue,
                              icon: Icons.volume_up_rounded,
                              text: 'Nghe mẫu chuẩn',
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                AudioService().speak(
                                  _assessment.targetSentence,
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DuoButton(
                              height: 42,
                              fontSize: 13,
                              variant: DuoButtonVariant.secondaryWhite,
                              icon: Icons.slow_motion_video_rounded,
                              text: 'Nghe chậm',
                              textColor: AppColors.textDark,
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                AudioService().speak(
                                  _assessment.targetSentence,
                                  isSlow: true,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 3. DYNAMIC PRONUNCIATION TIP CARD
                DuoCard(
                  borderRadius: 18,
                  borderColor: const Color(0xFFFFCDD2),
                  shadowColor: const Color(0xFFEF9A9A),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: AppColors.redLight,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.lightbulb_rounded,
                                  color: AppColors.red,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Mẹo phát âm chuẩn',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.redShadow,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.redLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Focus Tip',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.redShadow,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _selectedWord?.tip?.isNotEmpty == true
                            ? _selectedWord!.tip!
                            : _assessment.mainTip,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 13,
                          color: AppColors.textDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 4. CADENCE & RHYTHM CARD
                DuoCard(
                  borderRadius: 18,
                  borderColor: AppColors.greenLight,
                  shadowColor: AppColors.greenLight,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.greenLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.graphic_eq_rounded,
                          color: AppColors.greenShadow,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nhịp điệu & Lưu loát',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textDark,
                              ),
                            ),
                            Text(
                              !_pronunciationAttempted
                                  ? 'Bấm Micro bên dưới và đọc to câu trên để chấm điểm'
                                  : 'Tốc độ nói tự nhiên • ${_assessment.cadenceWpm} từ/phút',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: !_pronunciationAttempted
                              ? const Color(0xFFF1F5F9)
                              : (_assessment.overallScore >= 55
                                    ? AppColors.greenLight
                                    : AppColors.redLight),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          !_pronunciationAttempted
                              ? 'Chờ đọc'
                              : (_assessment.overallScore >= 85
                                    ? 'Xuất sắc'
                                    : (_assessment.overallScore >= 55
                                          ? 'Đạt'
                                          : 'Cần luyện')),
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: !_pronunciationAttempted
                                ? AppColors.textMedium
                                : (_assessment.overallScore >= 55
                                      ? AppColors.greenShadow
                                      : AppColors.redShadow),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // 5. ANIMATED MICROPHONE RECORDING AREA
                Center(
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: _toggleRecord,
                        child: AnimatedBuilder(
                          animation: _micPulseAnimation,
                          builder: (context, child) {
                            final pulseScale = _isRecording
                                ? _micPulseAnimation.value
                                : 1.0;
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  width: 90 * pulseScale,
                                  height: 90 * pulseScale,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.purple.withValues(
                                      alpha: 0.18,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 76 * pulseScale,
                                  height: 76 * pulseScale,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.purple.withValues(
                                      alpha: 0.35,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: AppColors.purple,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.purpleShadow,
                                      width: 1,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: AppColors.purpleShadow,
                                        offset: Offset(0, 5),
                                        blurRadius: 12,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    _isRecording
                                        ? Icons.graphic_eq_rounded
                                        : Icons.mic_rounded,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _isRecording
                            ? 'Đang lắng nghe... (Chạm để dừng)'
                            : 'Chạm để Nói & Chấm điểm',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.purpleShadow,
                        ),
                      ),
                      if (_isRecording) ...[
                        const SizedBox(height: 8),
                        ValueListenableBuilder<double>(
                          valueListenable: SpeechService().micLevel,
                          builder: (context, level, _) {
                            return Container(
                              width: 140,
                              height: 8,
                              decoration: BoxDecoration(
                                color: AppColors.purpleLight,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: (0.12 + level * 0.88).clamp(
                                  0.12,
                                  1.0,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.purple,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      if (_liveSpokenText.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.purpleLight.withValues(
                              alpha: 0.45,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.purple.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            'Bạn đã nói: "$_liveSpokenText"',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.purpleShadow,
                            ),
                          ),
                        ),
                      ],
                      if (_speechError != null) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            _speechError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.redShadow,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),

        // Bottom Sticky COMPLETE / CONTINUE Button
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: AppColors.cardBorder, width: 1.5),
            ),
          ),
          child: DuoButton(
            text: remainingRetries > 0
                ? 'LÀM LẠI CÂU SAI ($remainingRetries) →'
                : (!_pronunciationAttempted && !_hasMicHardwareError
                      ? 'BẤM MICRO ĐỂ ĐỌC CÂU TRÊN 🎙️'
                      : 'HOÀN THÀNH BÀI HỌC →'),
            height: 52,
            fontSize: 16,
            variant: remainingRetries > 0
                ? DuoButtonVariant.primaryGreen
                : ((!_pronunciationAttempted && !_hasMicHardwareError)
                      ? DuoButtonVariant.blue
                      : (blockedOnPronunciation
                            ? DuoButtonVariant.orange
                            : DuoButtonVariant.primaryGreen)),
            onPressed: _handlePronunciationPrimaryAction,
          ),
        ),
      ],
    );
  }

  Widget _buildWordChunk(WordScore w) {
    final isGraded = _pronunciationAttempted && w.status != 'pending';
    Color textColor = AppColors.textDark;
    Color pillColor = const Color(0xFFE2E8F0);
    Color pillText = AppColors.textMedium;

    if (isGraded) {
      if (w.status == 'yellow') {
        textColor = AppColors.orange;
        pillColor = const Color(0xFFFFF0D4);
        pillText = AppColors.orangeShadow;
      } else if (w.status == 'red') {
        textColor = AppColors.red;
        pillColor = AppColors.redLight;
        pillText = AppColors.redShadow;
      } else {
        textColor = AppColors.green;
        pillColor = AppColors.greenLight;
        pillText = AppColors.greenShadow;
      }
    }

    final isSelected = _selectedWord?.word == w.word;

    return GestureDetector(
      onTap: () {
        setState(() => _selectedWord = w);
        HapticFeedback.lightImpact();
        AudioService().speakWord(w.word);
        showTapWordTranslationPopup(context, w.word);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected
              ? (isGraded
                    ? pillColor.withValues(alpha: 0.45)
                    : AppColors.blueLight.withValues(alpha: 0.55))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: isSelected
              ? Border.all(
                  color: isGraded ? textColor : AppColors.blue,
                  width: 1.5,
                )
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              w.word,
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: textColor,
              ),
            ),
            if (isGraded) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: pillColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${w.score}%',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: pillText,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
