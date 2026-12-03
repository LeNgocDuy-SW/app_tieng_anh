import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/duo_progress_bar.dart';
import '../../core/widgets/tap_translate_text.dart';
import '../../models/vocab_word.dart';
import '../../providers/curriculum_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/audio_service.dart';
import '../../services/dictionary_service.dart';
import '../../services/speech_service.dart';
import '../practice/review_screen.dart';

enum _VocabExerciseKind {
  speakWord,
  matchPairs,
  quizEnToVi,
  quizViToEn,
  listenPick,
}

class _VocabStep {
  final _VocabExerciseKind kind;
  final VocabWord? targetWord;
  final List<VocabWord> pairWords;
  final List<String> options;
  final String? correctOption;

  const _VocabStep({
    required this.kind,
    this.targetWord,
    this.pairWords = const [],
    this.options = const [],
    this.correctOption,
  });
}

class VocabSrsScreen extends ConsumerStatefulWidget {
  const VocabSrsScreen({super.key});

  @override
  ConsumerState<VocabSrsScreen> createState() => _VocabSrsScreenState();
}

class _VocabSrsScreenState extends ConsumerState<VocabSrsScreen>
    with SingleTickerProviderStateMixin {
  int _activeTabIndex = 0; // 0: Packs / Study, 1: Saved Words
  int?
  _activeSessionPackIndex; // null -> show Pack selector; non-null -> inside finite pack workout

  // Active pack session state
  List<_VocabStep> _sessionSteps = [];
  int _stepIndex = 0;
  bool _packCompletedInSession = false;
  final Map<String, String> _sessionRecallRatings = {};

  // Speak flashcard state
  bool _isFlipped = false;
  bool _isListeningForFlip = false;
  String _liveSpokenText = '';
  int? _lastSpeechAccuracy;
  bool? _lastSpeechPassed;

  // Matching pairs state
  List<VocabWord> _leftMatchWords = [];
  List<VocabWord> _rightMatchMeanings = [];
  String? _selectedLeftId;
  String? _selectedRightId;
  final Set<String> _matchedPairIds = {};
  String? _wrongPairMessage;

  // Quiz / ListenPick state
  String? _selectedQuizOption;
  bool _quizChecked = false;
  bool _quizCorrect = false;

  // Dictionary IPA/MP3 cache
  final Map<String, DictionaryEntry> _dictCache = {};
  final Set<String> _fetchingWords = {};
  late AnimationController _flipController;
  late Animation<double> _flipAnimation;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _flipAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _flipController, curve: Curves.easeInOutBack),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cur = ref.read(curriculumProvider);
      if (cur != null) {
        ref.read(vocabularyProvider.notifier).syncFromCurriculum(cur);
      }
    });
  }

  @override
  void dispose() {
    _flipController.dispose();
    SpeechService().stopListening();
    super.dispose();
  }

  Future<void> _ensureDictionaryLoaded(String rawWord) async {
    final key = rawWord.trim().toLowerCase();
    if (key.isEmpty ||
        _dictCache.containsKey(key) ||
        _fetchingWords.contains(key)) {
      return;
    }
    _fetchingWords.add(key);
    final entry = await DictionaryService.lookupWord(rawWord);
    _fetchingWords.remove(key);
    if (entry != null && mounted) {
      setState(() => _dictCache[key] = entry);
    }
  }

  void _startPackSession(int packIndex) {
    _sessionRecallRatings.clear();
    final vocabState = ref.read(vocabularyProvider);
    final packWords = vocabState.wordsForPack(packIndex);
    if (packWords.isEmpty) return;

    ref.read(vocabularyProvider.notifier).selectPack(packIndex);
    final allWords = vocabState.words;
    final rng = math.Random(packIndex * 31 + packWords.length);
    final List<_VocabStep> steps = [];

    // 1. Speak word 0
    steps.add(
      _VocabStep(kind: _VocabExerciseKind.speakWord, targetWord: packWords[0]),
    );

    // 2. EN -> VI concise meaning quiz (pick from packWords[1] or [0])
    final quizWord1 = packWords.length > 1 ? packWords[1] : packWords[0];
    final correctVi = DictionaryService.conciseMeaning(quizWord1.meaning);
    final viDistractors = _collectMeaningDistractors(allWords, correctVi, rng);
    final viOpts = [correctVi, ...viDistractors]..shuffle(rng);
    steps.add(
      _VocabStep(
        kind: _VocabExerciseKind.quizEnToVi,
        targetWord: quizWord1,
        options: viOpts,
        correctOption: correctVi,
      ),
    );

    // 3. Matching pairs (when >= 2 words in pack)
    if (packWords.length >= 2) {
      steps.add(
        _VocabStep(
          kind: _VocabExerciseKind.matchPairs,
          pairWords: packWords.take(4).toList(),
        ),
      );
    }

    // 4. VI -> EN choice (word 2 or 0)
    final quizWord2 = packWords.length > 2 ? packWords[2] : packWords.first;
    final enDistractors = _collectWordDistractors(
      allWords,
      quizWord2.word,
      rng,
    );
    final enOpts = [quizWord2.word, ...enDistractors]..shuffle(rng);
    steps.add(
      _VocabStep(
        kind: _VocabExerciseKind.quizViToEn,
        targetWord: quizWord2,
        options: enOpts,
        correctOption: quizWord2.word,
      ),
    );

    // 5. Speak word 3 (if pack has >= 4 words)
    if (packWords.length >= 4) {
      steps.add(
        _VocabStep(
          kind: _VocabExerciseKind.speakWord,
          targetWord: packWords[3],
        ),
      );
    }

    // 6. Listen & pick the spoken English word
    final listenWord = packWords.length >= 5 ? packWords[4] : packWords.last;
    final listenDistractors = _collectWordDistractors(
      allWords,
      listenWord.word,
      rng,
    );
    final listenOpts = [listenWord.word, ...listenDistractors]..shuffle(rng);
    steps.add(
      _VocabStep(
        kind: _VocabExerciseKind.listenPick,
        targetWord: listenWord,
        options: listenOpts,
        correctOption: listenWord.word,
      ),
    );

    setState(() {
      _activeSessionPackIndex = packIndex;
      _sessionSteps = steps;
      _stepIndex = 0;
      _packCompletedInSession = false;
      _resetPerStepState();
    });
    _prepareCurrentStepMedia();
  }

  List<String> _collectMeaningDistractors(
    List<VocabWord> pool,
    String exclude,
    math.Random rng,
  ) {
    final fallbackVi = [
      'Chuyến bay',
      'Cà phê',
      'Họp nhóm',
      'Khách sạn',
      'Hộ chiếu',
      'Lịch trình',
    ];
    final candidates = <String>{};
    for (final w in pool) {
      final m = DictionaryService.conciseMeaning(w.meaning);
      if (m.isNotEmpty && m.toLowerCase() != exclude.toLowerCase()) {
        candidates.add(m);
      }
    }
    final list = candidates.toList()..shuffle(rng);
    for (final f in fallbackVi) {
      if (list.length >= 3) break;
      if (f.toLowerCase() != exclude.toLowerCase() && !list.contains(f)) {
        list.add(f);
      }
    }
    return list.take(3).toList();
  }

  List<String> _collectWordDistractors(
    List<VocabWord> pool,
    String excludeWord,
    math.Random rng,
  ) {
    final fallbackEn = [
      'Airport',
      'Schedule',
      'Passport',
      'Coffee',
      'Project',
      'Ticket',
    ];
    final candidates = <String>{};
    for (final w in pool) {
      if (w.word.isNotEmpty &&
          w.word.toLowerCase() != excludeWord.toLowerCase()) {
        candidates.add(w.word);
      }
    }
    final list = candidates.toList()..shuffle(rng);
    for (final f in fallbackEn) {
      if (list.length >= 3) break;
      if (f.toLowerCase() != excludeWord.toLowerCase() && !list.contains(f)) {
        list.add(f);
      }
    }
    return list.take(3).toList();
  }

  // A pack tests a word several ways. Schedule it once; a later mistake can
  // shorten that interval, but repeated correct questions cannot inflate it.
  void _recordWordResult(VocabWord word, bool correct) {
    final rating = correct ? 'Good' : 'Again';
    final previous = _sessionRecallRatings[word.id];
    if (previous == 'Again' || previous == rating) return;
    _sessionRecallRatings[word.id] = rating;
    unawaited(
      ref.read(vocabularyProvider.notifier).reviewWord(word.id, rating).then((
        saved,
      ) {
        if (!saved) _sessionRecallRatings.remove(word.id);
      }),
    );
  }

  void _resetPerStepState() {
    SpeechService().cancelListening();
    if (_isFlipped) _flipController.reset();
    _isFlipped = false;
    _isListeningForFlip = false;
    _liveSpokenText = '';
    _lastSpeechAccuracy = null;
    _lastSpeechPassed = null;

    _selectedLeftId = null;
    _selectedRightId = null;
    _matchedPairIds.clear();
    _wrongPairMessage = null;

    _selectedQuizOption = null;
    _quizChecked = false;
    _quizCorrect = false;

    if (_stepIndex < _sessionSteps.length) {
      final step = _sessionSteps[_stepIndex];
      if (step.kind == _VocabExerciseKind.matchPairs) {
        final rng = math.Random(
          _stepIndex + (_activeSessionPackIndex ?? 0) * 17,
        );
        _leftMatchWords = List<VocabWord>.from(step.pairWords)..shuffle(rng);
        _rightMatchMeanings = List<VocabWord>.from(step.pairWords)
          ..shuffle(math.Random(rng.nextInt(9999) + 1));
      }
    }
  }

  void _prepareCurrentStepMedia() {
    if (_stepIndex >= _sessionSteps.length) return;
    final step = _sessionSteps[_stepIndex];
    if (step.targetWord != null) {
      _ensureDictionaryLoaded(step.targetWord!.word);
    }
  }

  void _advanceSessionStep() {
    HapticFeedback.mediumImpact();
    AudioService().playTapPop();
    if (_stepIndex + 1 < _sessionSteps.length) {
      setState(() {
        _stepIndex++;
        _resetPerStepState();
      });
      _prepareCurrentStepMedia();
    } else {
      final completedPack = _activeSessionPackIndex;
      setState(() {
        _packCompletedInSession = true;
      });
      AudioService().playCelebrationFanfare();
      if (completedPack != null) {
        ref.read(vocabularyProvider.notifier).markPackCompleted(completedPack);
      }
    }
  }

  void _flipCard() {
    HapticFeedback.lightImpact();
    AudioService().playTapPop();
    if (_isFlipped) {
      _flipController.reverse();
    } else {
      _flipController.forward();
    }
    setState(() => _isFlipped = !_isFlipped);
  }

  Future<void> _toggleSayToFlip(String targetWord) async {
    HapticFeedback.mediumImpact();
    if (_isListeningForFlip) {
      setState(() => _liveSpokenText = '⏳ Đang xử lý...');
      await SpeechService().stopListening();
      if (mounted) setState(() => _isListeningForFlip = false);
      return;
    }

    setState(() {
      _isListeningForFlip = true;
      _liveSpokenText = '';
      _lastSpeechAccuracy = null;
      _lastSpeechPassed = null;
    });

    final started = await SpeechService().startListening(
      preferredLocalePrefix: 'en',
      listenFor: const Duration(seconds: 7),
      pauseFor: const Duration(milliseconds: 850),
      onResult: (words, isFinal) async {
        if (!mounted) return;
        final trimmed = words.trim();
        if (trimmed.isNotEmpty) {
          final acc = SpeechService.evaluateWordAccuracy(targetWord, trimmed);
          final passed = acc >= 75;
          setState(() {
            _liveSpokenText = trimmed;
            _lastSpeechAccuracy = acc;
            _lastSpeechPassed = passed;
          });

          if (passed || isFinal) {
            final matching = ref
                .read(vocabularyProvider)
                .words
                .where((word) => word.word == targetWord);
            if (matching.isNotEmpty) _recordWordResult(matching.first, passed);
          }
          if (passed) {
            await SpeechService().stopListening();
            if (!mounted) return;
            setState(() => _isListeningForFlip = false);
            AudioService().playSuccessChime();
            if (!_isFlipped) {
              _flipController.forward();
              setState(() => _isFlipped = true);
            }
          } else if (isFinal) {
            setState(() => _isListeningForFlip = false);
            AudioService().playErrorTone();
          }
        } else if (isFinal) {
          setState(() {
            _isListeningForFlip = false;
            _lastSpeechAccuracy = 0;
            _lastSpeechPassed = false;
            _liveSpokenText = '⚠️ Chưa nghe rõ';
          });
        }
      },
      onStatus: (status) {
        if (mounted && (status == 'done' || status == 'notListening')) {
          setState(() => _isListeningForFlip = false);
        }
      },
      onError: (err) {
        if (mounted) {
          setState(() {
            _isListeningForFlip = false;
            _lastSpeechAccuracy = null;
            _lastSpeechPassed = false;
            _liveSpokenText = '⚠️ Lỗi mic ($err)';
          });
        }
      },
    );

    if (!started && mounted) {
      setState(() {
        _isListeningForFlip = false;
        _liveSpokenText = '⚠️ Chưa có quyền Micro';
      });
    }
  }

  void _handleMatchTap({String? leftId, String? rightId}) {
    HapticFeedback.lightImpact();
    setState(() {
      _wrongPairMessage = null;
      if (leftId != null) _selectedLeftId = leftId;
      if (rightId != null) _selectedRightId = rightId;
    });

    if (_selectedLeftId != null && _selectedRightId != null) {
      final isMatch = _selectedLeftId == _selectedRightId;
      if (isMatch) {
        final matchedWord = _leftMatchWords.firstWhere(
          (w) => w.word.toLowerCase() == _selectedLeftId,
        );
        AudioService().playSuccessChime();
        AudioService().speakWord(matchedWord.word);
        _recordWordResult(matchedWord, true);
        setState(() {
          _matchedPairIds.add(_selectedLeftId!);
          _selectedLeftId = null;
          _selectedRightId = null;
        });
      } else {
        AudioService().playErrorTone();
        setState(() {
          final wrong = _leftMatchWords.where(
            (word) => word.word.toLowerCase() == _selectedLeftId,
          );
          if (wrong.isNotEmpty) _recordWordResult(wrong.first, false);
          _wrongPairMessage = 'Chưa khớp cặp này, thử chọn lại nhé!';
          _selectedLeftId = null;
          _selectedRightId = null;
        });
      }
    }
  }

  void _checkQuizStep(_VocabStep step) {
    if (_selectedQuizOption == null || _quizChecked) return;
    HapticFeedback.mediumImpact();
    final isRight = _selectedQuizOption == step.correctOption;
    if (step.targetWord != null) _recordWordResult(step.targetWord!, isRight);
    setState(() {
      _quizChecked = true;
      _quizCorrect = isRight;
    });
    if (isRight) {
      AudioService().playSuccessChime();
      if (step.targetWord != null) {
        AudioService().speakWord(step.targetWord!.word);
      }
    } else {
      AudioService().playErrorTone();
    }
  }

  Future<void> _generateAndOpenFreshPack() async {
    final notifier = ref.read(vocabularyProvider.notifier);
    final added = await notifier.generateAndAppendNewPack();
    if (!mounted) return;
    final stateNow = ref.read(vocabularyProvider);
    if (added > 0 && stateNow.packCount > 0) {
      AudioService().playCelebrationFanfare();
      _startPackSession(stateNow.packCount - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vocabState = ref.watch(vocabularyProvider);
    final words = vocabState.words;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            const SectionHeading(
              eyebrow: 'THÊM TỪ MỚI, THÊM TỰ TIN',
              title: 'Khu vườn từ vựng',
              subtitle: 'Gieo một từ mới. Nhớ thêm mỗi ngày.',
              icon: Icons.style_outlined,
            ),
            // Tab switch: Học theo Phần vs Kho từ vựng
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: DuoButton(
                      text: 'Các phần (${vocabState.packCount})',
                      height: 44,
                      fontSize: 14,
                      variant: _activeTabIndex == 0
                          ? DuoButtonVariant.primaryGreen
                          : DuoButtonVariant.secondaryWhite,
                      onPressed: () => setState(() => _activeTabIndex = 0),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DuoButton(
                      text: 'Kho từ (${words.length})',
                      height: 44,
                      fontSize: 14,
                      variant: _activeTabIndex == 1
                          ? DuoButtonVariant.primaryGreen
                          : DuoButtonVariant.secondaryWhite,
                      onPressed: () => setState(() {
                        _activeTabIndex = 1;
                      }),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            Expanded(
              child: _activeTabIndex == 1
                  ? _buildSavedWordsList(words)
                  : (_activeSessionPackIndex == null
                        ? _buildPacksOverview(vocabState)
                        : _buildActivePackWorkout(vocabState)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPacksOverview(VocabularyState vocabState) {
    final packCount = vocabState.packCount;
    final completedCount = vocabState.completedPackIndices
        .where((i) => i < packCount)
        .length;
    final double overallProgress = packCount > 0
        ? (completedCount / packCount).clamp(0.0, 1.0)
        : 0.0;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        if (vocabState.isLoading) const LinearProgressIndicator(),
        if (vocabState.storageError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              vocabState.storageError!,
              style: const TextStyle(color: AppColors.redShadow),
            ),
          ),
        Material(
          color: AppColors.greenBackground,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: vocabState.isLoading
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReviewScreen(),
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const Icon(Icons.history_rounded, color: AppColors.green),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ôn từ đúng lúc',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${vocabState.dueWords.length} từ đến hạn · Lịch ôn theo mức độ nhớ',
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.green,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        // Finite Summary Progress Card
        DuoCard(
          padding: const EdgeInsets.all(14),
          borderRadius: 18,
          borderColor: AppColors.cardBorder,
          shadowColor: const Color(0xFF7DD3FC),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Từng từ, từng bước tiến',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textDark,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.greenLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$completedCount/$packCount phần',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: AppColors.greenShadow,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Mỗi phần chỉ ${VocabularyState.packSize} từ với nhiều trò chơi: Nói phát âm, Nối cặp Anh–Việt & Trắc nghiệm.',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 13.5,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMedium,
                ),
              ),
              const SizedBox(height: 10),
              DuoProgressBar(progress: overallProgress, height: 9),
            ],
          ),
        ),

        const SizedBox(height: 14),

        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 620 ? 2 : 1;
            final width = (box.maxWidth - (columns - 1) * 14) / columns;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (int i = 0; i < packCount; i++)
                  SizedBox(width: width, child: _buildPackCard(vocabState, i)),
              ],
            );
          },
        ),
        const SizedBox(height: 16),

        // AI Expand Unlimited New Words Card
        const SizedBox(height: 4),
        DuoCard(
          padding: const EdgeInsets.all(16),
          borderRadius: 20,
          borderColor: AppColors.purple.withValues(alpha: 0.4),
          shadowColor: AppColors.purpleShadow.withValues(alpha: 0.3),
          child: Column(
            children: [
              Text(
                'Thêm từ mới cho hành trình của bạn',
                textAlign: TextAlign.start,
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'AI sẽ biên soạn thêm Phần ${packCount + 1} (${VocabularyState.packSize} từ mới chưa trùng lặp) để bạn luyện tiếp.',
                textAlign: TextAlign.start,
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMedium,
                ),
              ),
              const SizedBox(height: 12),
              DuoButton(
                text: vocabState.isGeneratingNewPack
                    ? 'Đang tạo từ mới...'
                    : 'Khám phá phần ${packCount + 1}',
                height: 48,
                fontSize: 14,
                variant: DuoButtonVariant.purple,
                isLoading: vocabState.isGeneratingNewPack,
                onPressed: vocabState.isGeneratingNewPack
                    ? null
                    : _generateAndOpenFreshPack,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPackCard(VocabularyState vocabState, int packIndex) {
    final words = vocabState.wordsForPack(packIndex);
    final done = vocabState.completedPackIndices.contains(packIndex);
    final colors = [
      AppColors.blue,
      AppColors.green,
      AppColors.orange,
      AppColors.purple,
    ];
    final accent = colors[packIndex % colors.length];
    return DuoCard(
      padding: const EdgeInsets.all(18),
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  done ? Icons.verified_rounded : Icons.style_rounded,
                  color: accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phần ${packIndex + 1}',
                      style: const TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${words.length} từ mới · Nói, nghe & ghi nhớ',
                      style: const TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 12,
                        color: AppColors.textMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final word in words.take(3))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    word.word,
                    style: const TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 12,
                      color: AppColors.textMedium,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  done ? 'Đã hoàn thành' : 'Sẵn sàng khám phá',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 12,
                    color: done ? AppColors.green : AppColors.textLight,
                  ),
                ),
              ),
              SizedBox(
                width: 112,
                child: DuoButton(
                  text: done ? 'Ôn lại' : 'Học ngay',
                  height: 48,
                  fontSize: 13,
                  color: accent,
                  icon: Icons.arrow_forward_rounded,
                  onPressed: () => _startPackSession(packIndex),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActivePackWorkout(VocabularyState vocabState) {
    final packIdx = _activeSessionPackIndex!;
    if (_packCompletedInSession) {
      return _buildPackCompletionState(vocabState, packIdx);
    }

    if (_sessionSteps.isEmpty) {
      return const Center(child: Text('Không có bài tập'));
    }

    final step = _sessionSteps[_stepIndex];
    final double progress = (_stepIndex + 1) / _sessionSteps.length;

    return Column(
      children: [
        // Top session progress header with Back to Pack List button
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  SpeechService().cancelListening();
                  setState(() => _activeSessionPackIndex = null);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.arrow_back_rounded,
                        size: 16,
                        color: AppColors.textDark,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Phần ${packIdx + 1}',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: DuoProgressBar(progress: progress, height: 10)),
              const SizedBox(width: 10),
              Text(
                '${_stepIndex + 1}/${_sessionSteps.length}',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textMedium,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: _buildExerciseBody(step),
          ),
        ),
      ],
    );
  }

  Widget _buildExerciseBody(_VocabStep step) {
    switch (step.kind) {
      case _VocabExerciseKind.speakWord:
        return _buildSpeakWordExercise(step.targetWord!);
      case _VocabExerciseKind.matchPairs:
        return _buildMatchPairsExercise();
      case _VocabExerciseKind.quizEnToVi:
        return _buildQuizStepView(step, isViToEn: false);
      case _VocabExerciseKind.quizViToEn:
        return _buildQuizStepView(step, isViToEn: true);
      case _VocabExerciseKind.listenPick:
        return _buildListenPickView(step);
    }
  }

  Widget _buildSpeakWordExercise(VocabWord currentWord) {
    final wordKey = currentWord.word.trim().toLowerCase();
    final dictEntry =
        _dictCache[wordKey] ?? DictionaryService.getCached(currentWord.word);

    return Column(
      children: [
        // 3D Flip Card
        GestureDetector(
          onTap: _flipCard,
          child: AnimatedBuilder(
            animation: _flipAnimation,
            builder: (context, child) {
              final angle = _flipAnimation.value * math.pi;
              final isUnder = angle > (math.pi / 2);

              return Transform(
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.001)
                  ..rotateY(angle),
                alignment: Alignment.center,
                child: isUnder
                    ? Transform(
                        transform: Matrix4.identity()..rotateY(math.pi),
                        alignment: Alignment.center,
                        child: _buildCardBack(currentWord, dictEntry),
                      )
                    : _buildCardFront(currentWord, dictEntry),
              );
            },
          ),
        ),

        const SizedBox(height: 18),

        Row(
          children: [
            Expanded(
              flex: 2,
              child: DuoButton(
                height: 50,
                variant: DuoButtonVariant.secondaryWhite,
                icon: Icons.flip_rounded,
                text: _isFlipped ? 'Mặt trước' : 'Xem nghĩa',
                textColor: AppColors.textDark,
                fontSize: 14,
                onPressed: _flipCard,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: DuoButton(
                height: 50,
                variant: DuoButtonVariant.primaryGreen,
                text: 'Từ tiếp theo →',
                fontSize: 15,
                onPressed: _advanceSessionStep,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCardFront(VocabWord currentWord, DictionaryEntry? dictEntry) {
    final displayIpa = (dictEntry != null && dictEntry.ipa.isNotEmpty)
        ? dictEntry.ipa
        : currentWord.ipa;
    final displayExample = currentWord.exampleSentence.trim().isNotEmpty
        ? currentWord.exampleSentence
        : (dictEntry?.example ?? '');

    return DuoCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Container(
            height: 112,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF9EC),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFFECC4), width: 1.5),
            ),
            child: const Center(
              child: CapyMascotWidget(state: MascotState.encouraging, size: 88),
            ),
          ),

          const SizedBox(height: 14),

          TapTranslateText(
            currentWord.word,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'CapySans',
              fontSize: 29,
              fontWeight: FontWeight.w900,
              color: AppColors.textDark,
            ),
            knownWordMeanings: {
              currentWord.word.toLowerCase(): DictionaryService.conciseMeaning(
                currentWord.meaning,
              ),
            },
          ),

          const SizedBox(height: 6),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.purpleLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '(${currentWord.partOfSpeech})',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.purpleShadow,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F0F0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    displayIpa,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMedium,
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: DuoButton(
                  height: 46,
                  variant: DuoButtonVariant.blue,
                  icon: Icons.volume_up_rounded,
                  text: 'Nghe từ',
                  fontSize: 14.5,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    AudioService().speakWord(currentWord.word);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DuoButton(
                  height: 46,
                  variant: _isListeningForFlip
                      ? DuoButtonVariant.red
                      : DuoButtonVariant.orange,
                  icon: _isListeningForFlip
                      ? Icons.graphic_eq_rounded
                      : Icons.mic_rounded,
                  text: _isListeningForFlip ? 'Đang nghe...' : 'Nói để luyện',
                  fontSize: 14.5,
                  onPressed: () => _toggleSayToFlip(currentWord.word),
                ),
              ),
            ],
          ),

          // Compact mic box with ONLY a small % pill inline inside the box (no verbose text!)
          if (_isListeningForFlip ||
              _liveSpokenText.isNotEmpty ||
              _lastSpeechAccuracy != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _isListeningForFlip
                    ? const Color(0xFFFFF7ED)
                    : (_lastSpeechPassed == true
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isListeningForFlip
                      ? AppColors.orange
                      : (_lastSpeechPassed == true
                            ? AppColors.green
                            : AppColors.cardBorder),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _liveSpokenText.isEmpty
                              ? '🎙️ Nói "${currentWord.word}"...'
                              : (_liveSpokenText.startsWith('⚠️') ||
                                        _liveSpokenText.startsWith('⏳')
                                    ? _liveSpokenText
                                    : '"$_liveSpokenText"'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: _liveSpokenText.startsWith('⚠️')
                                ? AppColors.redShadow
                                : AppColors.textDark,
                          ),
                        ),
                      ),
                      if (_lastSpeechAccuracy != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _lastSpeechPassed == true
                                ? AppColors.green
                                : AppColors.orange,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$_lastSpeechAccuracy%',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_isListeningForFlip) ...[
                    const SizedBox(height: 6),
                    ValueListenableBuilder<double>(
                      valueListenable: SpeechService().micLevel,
                      builder: (context, level, _) {
                        return Container(
                          width: 140,
                          height: 6,
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: (0.12 + level * 0.88).clamp(0.12, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppColors.orange,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (displayExample.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F9F6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.cardBorder, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TapTranslateText(
                    '"$displayExample"',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark,
                    ),
                  ),
                  if (currentWord.exampleTranslation.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      currentWord.exampleTranslation,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMedium,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCardBack(VocabWord currentWord, DictionaryEntry? dictEntry) {
    final conciseMeaning = DictionaryService.conciseMeaning(
      currentWord.meaning,
    );
    final hasExtraDict =
        dictEntry != null &&
        (dictEntry.synonyms.isNotEmpty || dictEntry.antonyms.isNotEmpty);

    return DuoCard(
      borderRadius: 24,
      borderColor: AppColors.green,
      shadowColor: AppColors.greenShadow,
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.greenLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'NGHĨA TIẾNG VIỆT',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: AppColors.greenShadow,
                  ),
                ),
              ),
              if (_lastSpeechAccuracy != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.green,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$_lastSpeechAccuracy%',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            conciseMeaning,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'CapySans',
              fontSize: 25,
              fontWeight: FontWeight.w900,
              color: AppColors.textDark,
            ),
          ),
          if (hasExtraDict) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: dictEntry.synonyms.take(4).map((s) {
                return GestureDetector(
                  onTap: () => showTapWordTranslationPopup(context, s),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.greenLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      s,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.greenShadow,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 18),
          const CapyMascotWidget(state: MascotState.celebrating, size: 76),
        ],
      ),
    );
  }

  Widget _buildMatchPairsExercise() {
    final allMatched = _matchedPairIds.length >= _leftMatchWords.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Nối từ tiếng Anh với nghĩa tiếng Việt đúng:',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Đã nối ${_matchedPairIds.length}/${_leftMatchWords.length} cặp',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.textMedium,
          ),
        ),
        const SizedBox(height: 14),

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // English column
            Expanded(
              child: Column(
                children: _leftMatchWords.map((w) {
                  final pairKey = w.word.toLowerCase();
                  final matched = _matchedPairIds.contains(pairKey);
                  final selected = _selectedLeftId == pairKey;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GestureDetector(
                      onTap: matched
                          ? null
                          : () => _handleMatchTap(leftId: pairKey),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: matched
                              ? AppColors.greenLight
                              : (selected ? AppColors.blueLight : Colors.white),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: matched
                                ? AppColors.green
                                : (selected
                                      ? AppColors.blue
                                      : AppColors.cardBorder),
                            width: 2,
                          ),
                        ),
                        child: Text(
                          w.word,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: matched
                                ? AppColors.greenShadow
                                : AppColors.textDark,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(width: 12),
            // Vietnamese column
            Expanded(
              child: Column(
                children: _rightMatchMeanings.map((w) {
                  final pairKey = w.word.toLowerCase();
                  final matched = _matchedPairIds.contains(pairKey);
                  final selected = _selectedRightId == pairKey;
                  final meaning = DictionaryService.conciseMeaning(w.meaning);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GestureDetector(
                      onTap: matched
                          ? null
                          : () => _handleMatchTap(rightId: pairKey),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: matched
                              ? AppColors.greenLight
                              : (selected ? AppColors.blueLight : Colors.white),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: matched
                                ? AppColors.green
                                : (selected
                                      ? AppColors.blue
                                      : AppColors.cardBorder),
                            width: 2,
                          ),
                        ),
                        child: Text(
                          meaning,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: matched
                                ? AppColors.greenShadow
                                : AppColors.textDark,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),

        if (_wrongPairMessage != null) ...[
          const SizedBox(height: 6),
          Center(
            child: Text(
              _wrongPairMessage!,
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.redShadow,
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),
        DuoButton(
          text: allMatched ? 'TIẾP TỤC →' : 'HÃY NỐI HẾT CÁC CẶP',
          height: 50,
          variant: allMatched
              ? DuoButtonVariant.primaryGreen
              : DuoButtonVariant.secondaryWhite,
          textColor: allMatched ? Colors.white : AppColors.textMedium,
          onPressed: allMatched ? _advanceSessionStep : null,
        ),
      ],
    );
  }

  Widget _buildQuizStepView(_VocabStep step, {required bool isViToEn}) {
    final target = step.targetWord!;
    final promptText = isViToEn
        ? DictionaryService.conciseMeaning(target.meaning)
        : target.word;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isViToEn
              ? 'Chọn từ tiếng Anh đúng với nghĩa:'
              : 'Chọn nghĩa tiếng Việt đúng:',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 12),

        DuoCard(
          padding: const EdgeInsets.all(16),
          borderColor: AppColors.blueLight,
          shadowColor: AppColors.cardShadow,
          child: Row(
            children: [
              const CapyMascotWidget(
                state: MascotState.idle,
                size: 54,
                animate: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      promptText,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textDark,
                      ),
                    ),
                    if (!isViToEn)
                      Text(
                        '(${target.partOfSpeech}) ${target.ipa}',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.purple,
                        ),
                      ),
                  ],
                ),
              ),
              if (!isViToEn)
                IconButton(
                  onPressed: () => AudioService().speakWord(target.word),
                  icon: const Icon(
                    Icons.volume_up_rounded,
                    color: AppColors.blue,
                    size: 26,
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        for (final opt in step.options) ...[
          _buildOptionTile(opt, step.correctOption!),
          const SizedBox(height: 10),
        ],

        const SizedBox(height: 8),
        DuoButton(
          text: _quizChecked ? 'TIẾP TỤC →' : 'KIỂM TRA',
          height: 50,
          variant: _quizChecked
              ? (_quizCorrect
                    ? DuoButtonVariant.primaryGreen
                    : DuoButtonVariant.orange)
              : (_selectedQuizOption != null
                    ? DuoButtonVariant.primaryGreen
                    : DuoButtonVariant.secondaryWhite),
          textColor: (_quizChecked || _selectedQuizOption != null)
              ? Colors.white
              : AppColors.textMedium,
          onPressed: _quizChecked
              ? _advanceSessionStep
              : (_selectedQuizOption != null
                    ? () => _checkQuizStep(step)
                    : null),
        ),
      ],
    );
  }

  Widget _buildListenPickView(_VocabStep step) {
    final target = step.targetWord!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Nghe phát âm và chọn đúng từ tiếng Anh:',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: DuoButton(
            width: 210,
            height: 56,
            variant: DuoButtonVariant.blue,
            icon: Icons.volume_up_rounded,
            text: 'Bấm để nghe từ',
            fontSize: 15,
            onPressed: () {
              HapticFeedback.lightImpact();
              AudioService().speakWord(target.word);
            },
          ),
        ),
        const SizedBox(height: 18),
        for (final opt in step.options) ...[
          _buildOptionTile(opt, step.correctOption!),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 8),
        DuoButton(
          text: _quizChecked ? 'TIẾP TỤC →' : 'KIỂM TRA',
          height: 50,
          variant: _quizChecked
              ? (_quizCorrect
                    ? DuoButtonVariant.primaryGreen
                    : DuoButtonVariant.orange)
              : (_selectedQuizOption != null
                    ? DuoButtonVariant.primaryGreen
                    : DuoButtonVariant.secondaryWhite),
          textColor: (_quizChecked || _selectedQuizOption != null)
              ? Colors.white
              : AppColors.textMedium,
          onPressed: _quizChecked
              ? _advanceSessionStep
              : (_selectedQuizOption != null
                    ? () => _checkQuizStep(step)
                    : null),
        ),
      ],
    );
  }

  Widget _buildOptionTile(String option, String correctAnswer) {
    final isSelected = _selectedQuizOption == option;
    final isRightOption = option == correctAnswer;

    Color bgColor = Colors.white;
    Color borderColor = AppColors.cardBorder;
    Color textColor = AppColors.textDark;

    if (_quizChecked) {
      if (isRightOption) {
        bgColor = AppColors.greenLight;
        borderColor = AppColors.green;
        textColor = AppColors.greenShadow;
      } else if (isSelected && !isRightOption) {
        bgColor = AppColors.redLight;
        borderColor = AppColors.red;
        textColor = AppColors.redShadow;
      }
    } else if (isSelected) {
      bgColor = AppColors.blueLight;
      borderColor = AppColors.blue;
      textColor = AppColors.blueShadow;
    }

    return GestureDetector(
      onTap: _quizChecked
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _selectedQuizOption = option);
            },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 2),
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

  Widget _buildPackCompletionState(
    VocabularyState vocabState,
    int completedPackIndex,
  ) {
    final hasNextPack = completedPackIndex + 1 < vocabState.packCount;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 12),
          const CapyMascotWidget(state: MascotState.celebrating, size: 120),
          const SizedBox(height: 16),
          Text(
            'Hoàn thành Phần ${completedPackIndex + 1}! 🎉',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'CapySans',
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '+20 XP & +15 Gems!\nBạn đã sẵn sàng mở khóa từ vựng mới chưa?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'CapySans',
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textMedium,
            ),
          ),
          const SizedBox(height: 24),
          if (hasNextPack)
            DuoButton(
              text: 'HỌC PHẦN ${completedPackIndex + 2} →',
              height: 52,
              variant: DuoButtonVariant.primaryGreen,
              onPressed: () => _startPackSession(completedPackIndex + 1),
            )
          else
            DuoButton(
              text: vocabState.isGeneratingNewPack
                  ? 'Đang tạo thêm từ mới...'
                  : '✨ NHẬN PHẦN TỪ MỚI (AI) →',
              height: 52,
              variant: DuoButtonVariant.purple,
              onPressed: vocabState.isGeneratingNewPack
                  ? null
                  : _generateAndOpenFreshPack,
            ),
          const SizedBox(height: 12),
          if (hasNextPack)
            DuoButton(
              text: vocabState.isGeneratingNewPack
                  ? 'Đang tạo thêm từ mới...'
                  : '✨ Tạo thêm Phần từ mới ngoài lộ trình',
              height: 46,
              variant: DuoButtonVariant.purple,
              fontSize: 13.5,
              onPressed: vocabState.isGeneratingNewPack
                  ? null
                  : _generateAndOpenFreshPack,
            ),
          const SizedBox(height: 12),
          DuoButton(
            text: 'Về danh sách các Phần',
            height: 46,
            variant: DuoButtonVariant.secondaryWhite,
            textColor: AppColors.textDark,
            onPressed: () => setState(() => _activeSessionPackIndex = null),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedWordsList(List words) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: words.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = words[index];
        return GestureDetector(
          onTap: () => showTapWordTranslationPopup(
            context,
            item.word,
            knownMeaning: item.meaning,
          ),
          child: DuoCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            item.word,
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              item.ipa,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 12,
                                color: AppColors.textMedium,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        DictionaryService.conciseMeaning(item.meaning),
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 13,
                          color: AppColors.textMedium,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => AudioService().speakWord(item.word),
                  icon: const Icon(
                    Icons.volume_up_rounded,
                    color: AppColors.blue,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
