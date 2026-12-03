import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../models/curriculum_model.dart';
import '../../providers/user_stats_provider.dart';
import '../../providers/curriculum_provider.dart';
import '../../services/audio_service.dart';
import '../../services/curriculum_generator_service.dart';
import '../../services/gemini_service.dart';
import '../pronunciation/pronunciation_lesson_modal.dart';
import '../practice/practice_hub_screen.dart';

class _FlatMapNodeEntry {
  final CurriculumUnit unit;
  final int sectionNumber;
  final int indexInUnit;
  final CurriculumNode node;
  final bool isFirstInUnit;
  final bool isPrevCompleted;

  const _FlatMapNodeEntry({
    required this.unit,
    required this.sectionNumber,
    required this.indexInUnit,
    required this.node,
    required this.isFirstInUnit,
    required this.isPrevCompleted,
  });
}

class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});

  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final GlobalKey _activeNodeKey = GlobalKey();
  int _activeScrollHint =
      0; // -1: active above viewport, 1: active below viewport, 0: visible
  bool _isLiveAi = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateActiveScrollHint);
    _scheduleScrollHintUpdate();
    _checkAiStatus();
  }

  void _scheduleScrollHintUpdate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateActiveScrollHint();
    });
  }

  void _updateActiveScrollHint() {
    final activeCtx = _activeNodeKey.currentContext;
    final vpCtx = _viewportKey.currentContext;
    if (activeCtx == null || vpCtx == null) {
      if (_activeScrollHint != 0 && mounted) {
        setState(() => _activeScrollHint = 0);
      }
      return;
    }

    final activeBox = activeCtx.findRenderObject() as RenderBox?;
    final vpBox = vpCtx.findRenderObject() as RenderBox?;
    if (activeBox == null ||
        vpBox == null ||
        !activeBox.hasSize ||
        !vpBox.hasSize) {
      return;
    }

    final topY = activeBox.localToGlobal(Offset.zero, ancestor: vpBox).dy;
    final bottomY = topY + activeBox.size.height;
    final vpHeight = vpBox.size.height;

    int nextHint = 0;
    if (bottomY < 56) {
      nextHint = -1;
    } else if (topY > vpHeight - 56) {
      nextHint = 1;
    }

    if (nextHint != _activeScrollHint && mounted) {
      setState(() => _activeScrollHint = nextHint);
    }
  }

  Future<void> _scrollToActiveNode() async {
    HapticFeedback.lightImpact();
    AudioService().playTapPop();

    final activeCtx = _activeNodeKey.currentContext;
    if (activeCtx != null) {
      await Scrollable.ensureVisible(
        activeCtx,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        alignment: 0.42,
      );
      _scheduleScrollHintUpdate();
    }
  }

  Future<void> _checkAiStatus() async {
    final live = await CurriculumGeneratorService.isGeneratedByLiveAi();
    if (mounted) {
      setState(() => _isLiveAi = live);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateActiveScrollHint);
    _scrollController.dispose();
    super.dispose();
  }

  void _openLesson(BuildContext context, CurriculumNode node) {
    final stats = ref.read(userStatsProvider);
    if (stats.hearts <= 0) {
      _showRefillHeartsPrompt(context, node);
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PronunciationLessonModal(
          lessonId: node.id,
          lessonTitle: node.title,
          node: node,
        ),
      ),
    );
  }

  void _showRefillHeartsPrompt(BuildContext context, CurriculumNode node) {
    final stats = ref.read(userStatsProvider);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Icon(Icons.favorite_rounded, color: AppColors.red, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Hết Tim Rồi! 💔',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Bạn đang còn 0/${stats.maxHearts} tim nên chưa thể bắt đầu "${node.title}". Hãy hồi đầy 5 tim để thử thách lại phần học này nhé!',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (stats.gems >= 20)
            DuoButton(
              text: '💎 ĐỔI 20 GEMS LẤY 5 TIM',
              height: 44,
              variant: DuoButtonVariant.blue,
              onPressed: () {
                ref.read(userStatsProvider.notifier).addGems(-20);
                ref.read(userStatsProvider.notifier).refillHearts();
                Navigator.of(ctx).pop();
                _openLesson(context, node);
              },
            ),
          if (stats.gems >= 20) const SizedBox(height: 8),
          DuoButton(
            text: 'HỒI NĂNG LƯỢNG & HỌC NGAY',
            height: 44,
            variant: DuoButtonVariant.primaryGreen,
            onPressed: () {
              ref.read(userStatsProvider.notifier).refillHearts();
              Navigator.of(ctx).pop();
              _openLesson(context, node);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showAiKeyDialog() async {
    final existingKey = await GeminiService.getApiKey() ?? '';
    if (!mounted) return;

    final controller = TextEditingController(text: existingKey);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFE2F0ED),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: AppColors.purple,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Cấu hình Gemini AI',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontWeight: FontWeight.w900,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nhập Google Gemini API Key để sinh trực tiếp lộ trình mới từ Google Gemini Flash:',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 13,
                  color: AppColors.textDark,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  hintText: 'AIzaSy...',
                  hintStyle: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 13,
                    color: AppColors.textMedium,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 14,
                          color: AppColors.textMedium,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Cơ chế hoạt động:',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '• Bấm "Lưu Key": Lưu key dùng cho lần sau.\n• Bấm "Tạo lại bằng AI ngay": Gọi Gemini sinh ngay 4 Units (24+ bài học) theo sở thích của bạn.',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 11,
                        color: AppColors.textMedium,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Đóng',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontWeight: FontWeight.w800,
                color: AppColors.textMedium,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.cardBorder,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              final key = controller.text.trim();
              await GeminiService.setApiKey(key);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      key.isNotEmpty
                          ? '✅ Đã lưu Gemini API Key!'
                          : 'Đã xóa API Key (Dùng bộ máy Offline).',
                    ),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                _checkAiStatus();
              }
            },
            child: Text(
              'Lưu Key',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.purple,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              final key = controller.text.trim();
              await GeminiService.setApiKey(key);
              if (ctx.mounted) Navigator.of(ctx).pop();

              if (!mounted) return;
              _triggerRegenerateWithAi();
            },
            child: Text(
              '⚡ Tạo Lại Bằng AI Ngay',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _triggerRegenerateWithAi() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        content: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CapyMascotWidget(state: MascotState.listening, size: 75),
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: AppColors.purple),
              const SizedBox(height: 16),
              Text(
                'Gemini Flash AI đang tạo dữ liệu...',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  color: AppColors.textDark,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Thiết kế 4 Units, 24 bài học, từ vựng và câu luyện phát âm cá nhân hóa.',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 12,
                  color: AppColors.textMedium,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );

    final savedSurvey =
        await CurriculumGeneratorService.getSavedSurveyResult() ??
        CurriculumGeneratorService.defaultSurvey;

    final newCurriculum =
        await CurriculumGeneratorService.generateInitialRoadmap(savedSurvey);

    if (mounted) {
      Navigator.of(context).pop();
      ref.read(curriculumProvider.notifier).setCurriculum(newCurriculum);
      await _checkAiStatus();

      if (!mounted) return;
      final totalNodes = newCurriculum.units.fold<int>(
        0,
        (sum, u) => sum + u.nodes.length,
      );
      final isAi = await CurriculumGeneratorService.isGeneratedByLiveAi();
      final lastError = await CurriculumGeneratorService.getLastAiError();

      if (!mounted) return;
      if (isAi) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '🎉 Gemini AI đã tạo thành công: ${newCurriculum.units.length} Units • $totalNodes bài học!',
            ),
            backgroundColor: AppColors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              lastError != null && lastError.isNotEmpty
                  ? '⚠️ Lỗi gọi Gemini: $lastError. Đã mở rộng lộ trình lên $totalNodes bài học dự phòng.'
                  : 'ℹ️ Đã mở rộng lộ trình lên ${newCurriculum.units.length} Units • $totalNodes bài học!',
            ),
            backgroundColor: AppColors.orange,
            duration: const Duration(seconds: 5),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _expandNextUnit(CurriculumModel current) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        content: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CapyMascotWidget(state: MascotState.listening, size: 75),
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: AppColors.purple),
              const SizedBox(height: 16),
              Text(
                'Đang thiết kế Đảo ${current.units.length + 1}...',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'AI đang biên soạn bài học và từ vựng mới cho bạn.',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 12,
                  color: AppColors.textMedium,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );

    final updated =
        await CurriculumGeneratorService.expandCurriculumWithNextUnit(current);
    if (mounted) {
      Navigator.of(context).pop();
      ref.read(curriculumProvider.notifier).setCurriculum(updated);
      AudioService().playSuccessChime();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('🚀 Đã thêm Đảo ${updated.units.length} thành công!'),
          backgroundColor: AppColors.purple,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userStats = ref.watch(userStatsProvider);
    final curriculum = ref.watch(curriculumProvider);

    final units = curriculum?.units.isNotEmpty == true
        ? curriculum!.units
        : CurriculumGeneratorService.getFallbackCurriculum(
            CurriculumGeneratorService.defaultSurvey,
          ).units;

    // Keep one sequential order across units for progress and lesson unlocking.
    final List<_FlatMapNodeEntry> flatEntries = [];
    String? targetActiveId;

    for (int uIndex = 0; uIndex < units.length; uIndex++) {
      final u = units[uIndex];
      for (int nIndex = 0; nIndex < u.nodes.length; nIndex++) {
        final n = u.nodes[nIndex];
        final isDone =
            n.isCompleted || userStats.completedLessonIds.contains(n.id);
        final bool isPrevDone =
            (uIndex == 0 && nIndex == 0) ||
            (nIndex > 0 &&
                (u.nodes[nIndex - 1].isCompleted ||
                    userStats.completedLessonIds.contains(
                      u.nodes[nIndex - 1].id,
                    ))) ||
            (nIndex == 0 &&
                uIndex > 0 &&
                units[uIndex - 1].nodes.isNotEmpty &&
                (units[uIndex - 1].nodes.last.isCompleted ||
                    userStats.completedLessonIds.contains(
                      units[uIndex - 1].nodes.last.id,
                    )));

        if (targetActiveId == null &&
            !isDone &&
            (n.isActive || userStats.activeLessonId == n.id)) {
          targetActiveId = n.id;
        }

        flatEntries.add(
          _FlatMapNodeEntry(
            unit: u,
            sectionNumber: uIndex + 1,
            indexInUnit: nIndex,
            node: n,
            isFirstInUnit: nIndex == 0,
            isPrevCompleted: isPrevDone,
          ),
        );
      }
    }

    _scheduleScrollHintUpdate();

    int donePlayable = 0;
    int totalPlayable = 0;
    for (final e in flatEntries) {
      if (e.node.type == 'lesson' || e.node.type == 'checkpoint') {
        totalPlayable++;
        if (e.node.isCompleted ||
            userStats.completedLessonIds.contains(e.node.id)) {
          donePlayable++;
        }
      }
    }
    final double mapProgress = totalPlayable > 0
        ? (donePlayable / totalPlayable).clamp(0.0, 1.0)
        : 0.0;

    targetActiveId ??= flatEntries.where((e) => e.node.type != 'chest' && !e.node.isCompleted && !userStats.completedLessonIds.contains(e.node.id)).firstOrNull?.node.id;
    final activeEntries = flatEntries.where((e) => e.node.id == targetActiveId);
    final active = activeEntries.isEmpty ? null : activeEntries.first;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          ClipRect(
            key: _viewportKey,
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'MỖI NGÀY, MỘT BƯỚC TIẾN',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 10,
                                letterSpacing: 1.6,
                                fontWeight: FontWeight.w700,
                                color: AppColors.green,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Hôm nay, học gì nhỉ?',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 27,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -.8,
                                color: AppColors.forest,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: _isLiveAi
                            ? 'Tùy chỉnh lộ trình AI'
                            : 'Thiết lập AI',
                        onPressed: _showAiKeyDialog,
                        icon: const Icon(
                          Icons.tune_rounded,
                          color: AppColors.textMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  AppEntrance(
                    key: _activeNodeKey,
                    child: _learningHero(
                      active?.node,
                      donePlayable,
                      totalPlayable,
                      mapProgress,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                    children: [
                      Expanded(
                        child: _summaryTile(
                          Icons.route_rounded,
                          '${units.length}',
                          'Chương học',
                          AppColors.blue,
                          AppColors.blueLight,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _summaryTile(
                          Icons.check_circle_outline_rounded,
                          '$donePlayable',
                          'Hoàn thành',
                          AppColors.green,
                          AppColors.greenBackground,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _summaryTile(
                          Icons.bolt_rounded,
                          '${userStats.totalXp}',
                          'Điểm XP',
                          AppColors.orange,
                          AppColors.orangeLight,
                        ),
                      ),
                    ],
                  ),
                  ),
                  const SizedBox(height: 24),
                  const PracticeHomeEntry(),
                  const SizedBox(height: 28),
                  const Text(
                    'Lộ trình của bạn',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Mỗi bài học mở ra một điều mới.',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 13,
                      color: AppColors.textMedium,
                    ),
                  ),
                  const SizedBox(height: 18),
                  for (int u = 0; u < units.length; u++) ...[
                    _chapterCard(
                      units[u],
                      u,
                      flatEntries
                          .where((e) => e.unit.id == units[u].id)
                          .toList(),
                      targetActiveId,
                      userStats,
                    ),
                    const SizedBox(height: 18),
                  ],
                  DuoCard(
                    backgroundColor: AppColors.blueLight,
                    borderColor: Colors.transparent,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.explore_rounded,
                          color: AppColors.blue,
                          size: 28,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Còn nhiều điều để khám phá',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Thêm chương mới khi bạn sẵn sàng tiến xa hơn.',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 14,
                            height: 1.5,
                            color: AppColors.textMedium,
                          ),
                        ),
                        const SizedBox(height: 18),
                        DuoButton(
                          text: 'Khám phá chương tiếp theo',
                          variant: DuoButtonVariant.blue,
                          fontSize: 13,
                          icon: Icons.add_rounded,
                          onPressed: () => _expandNextUnit(
                            curriculum ??
                                CurriculumGeneratorService.getFallbackCurriculum(
                                  CurriculumGeneratorService.defaultSurvey,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: IgnorePointer(
              ignoring: _activeScrollHint == 0,
              child: AnimatedOpacity(
                opacity: _activeScrollHint == 0 ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: FloatingActionButton.small(
                  heroTag: 'jump-to-lesson',
                  tooltip: 'Về bài đang học',
                  backgroundColor: AppColors.green,
                  foregroundColor: Colors.white,
                  onPressed: _scrollToActiveNode,
                  child: Icon(
                    _activeScrollHint < 0
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _learningHero(
    CurriculumNode? active,
    int done,
    int total,
    double progress,
  ) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < 500;
      return Container(
        padding: EdgeInsets.all(compact ? 22 : 28),
        decoration: BoxDecoration(
          color: AppColors.greenBackground,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.greenLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('BÀI HỌC TIẾP THEO', style: TextStyle(
                        fontSize: 11, letterSpacing: 1.3,
                        fontWeight: FontWeight.w700, color: AppColors.green,
                      )),
                      const SizedBox(height: 12),
                      Text(active?.title.replaceFirst(RegExp(r'^L\d+\s*[·•:]\s*'), '') ?? 'Một hành trình thật đáng tự hào!',
                        style: TextStyle(fontSize: compact ? 25 : 32,
                          height: 1.15, fontWeight: FontWeight.w900,
                          letterSpacing: -.8, color: AppColors.forest)),
                      const SizedBox(height: 10),
                      Text(active == null ? 'Bạn đã hoàn thành toàn bộ bài học.' : '${active.vocabList.length} từ mới · Nghe, nói & thực hành',
                        style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.textMedium)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: compact ? 76 : 150,
                  height: compact ? 90 : 150,
                  decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
                  child: CapyMascotWidget(size: compact ? 90 : 150),
                ),
              ],
            ),
            const SizedBox(height: 22),
            DuoButton(
              text: active == null ? 'Ôn lại bài đầu tiên' : 'Tiếp tục học',
              icon: Icons.play_arrow_rounded,
              onPressed: () {
                final curriculum = ref.read(curriculumProvider);
                final first = curriculum?.units.expand((u) => u.nodes).where((n) => n.type != 'chest').firstOrNull;
                if (active != null || first != null) _openLesson(context, active ?? first!);
              },
            ),
            const SizedBox(height: 20),
            Row(children: [
              const Icon(Icons.route_rounded, size: 16, color: AppColors.green),
              const SizedBox(width: 7),
              Expanded(child: Text('$done/$total bài đã hoàn thành', style: const TextStyle(fontSize: 12, color: AppColors.textMedium))),
              Text('${(progress * 100).round()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.green)),
            ]),
            const SizedBox(height: 9),
            TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 480),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value, minHeight: 6, borderRadius: BorderRadius.circular(20),
                backgroundColor: Colors.white, color: AppColors.green,
                semanticsLabel: 'Tiến độ lộ trình', semanticsValue: '${(value * 100).round()}%',
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _summaryTile(IconData icon, String value, String label, Color ink, Color bg) =>
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(icon, size: 17, color: ink),
        const SizedBox(width: 6),
        Flexible(child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -.6))),
      ]),
      const SizedBox(height: 5),
      Text(label, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.textMedium)),
    ]);

  Widget _chapterCard(
    CurriculumUnit unit,
    int index,
    List<_FlatMapNodeEntry> entries,
    String? targetActiveId,
    dynamic stats,
  ) {
    final colors = [
      AppColors.green,
      AppColors.blue,
      AppColors.orange,
      AppColors.purple,
    ];
    final accent = colors[index % colors.length];
    final completed = entries
        .where(
          (e) =>
              e.node.isCompleted ||
              stats.completedLessonIds.contains(e.node.id),
        )
        .length;
    final title = unit.title.replaceFirst(
      RegExp(r'^UNIT \d+:\s*', caseSensitive: false),
      '',
    );
    return DuoCard(
      padding: EdgeInsets.zero,
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            color: accent.withValues(alpha: .065),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Center(
                    child: Text(
                      '${index + 1}'.padLeft(2, '0'),
                      style: const TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CHƯƠNG ${index + 1} · $completed/${entries.length} HOÀN THÀNH',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 11,
                          letterSpacing: .5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 16,
                          height: 1.4,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (int i = 0; i < entries.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Divider(height: 1),
              ),
            _lessonRow(entries[i], targetActiveId, stats, accent),
          ],
        ],
      ),
    );
  }

  Widget _lessonRow(
    _FlatMapNodeEntry entry,
    String? activeId,
    dynamic stats,
    Color accent,
  ) {
    final node = entry.node;
    final done = node.isCompleted || stats.completedLessonIds.contains(node.id);
    final active = !done && node.id == activeId;
    if (node.type == 'chest') {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _buildGiftChestNode(
          context: context,
          node: node,
          isOpened: done,
          canClaim: !done && entry.isPrevCompleted,
        ),
      );
    }
    return Material(
      color: active ? AppColors.greenBackground : Colors.transparent,
      child: InkWell(
        onTap: () =>
            _handleNodeTap(context, node, isDone: done, isActive: active),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: done ? AppColors.greenLight : active ? accent : AppColors.background,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: .22),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : [],
                ),
                child: Icon(
                  done
                      ? Icons.check_rounded
                      : active
                      ? Icons.play_arrow_rounded
                      : Icons.lock_outline_rounded,
                  color: done ? AppColors.green : active ? Colors.white : AppColors.lockedIcon,
                  size: 22,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.title.replaceFirst(RegExp(r'^L\d+\s*[·:]\s*'), ''),
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: active || done
                            ? AppColors.textDark
                            : AppColors.textMedium,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      done
                          ? 'Đã hoàn thành · Ôn tập lại'
                          : active
                          ? 'Sẵn sàng cho bạn'
                          : '${node.vocabList.length} từ mới · Luyện phát âm',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 12,
                        color: active ? accent : AppColors.textLight,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                active
                    ? Icons.arrow_forward_rounded
                    : Icons.chevron_right_rounded,
                color: active ? accent : AppColors.cardShadow,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleNodeTap(
    BuildContext context,
    CurriculumNode node, {
    required bool isDone,
    required bool isActive,
  }) {
    HapticFeedback.lightImpact();
    if (isDone || isActive) {
      _openLesson(context, node);
    } else {
      _showLockedNotice(context, node.title);
    }
  }

  Widget _buildGiftChestNode({
    required BuildContext context,
    required CurriculumNode node,
    required bool isOpened,
    required bool canClaim,
  }) {
    final bool isLocked = !isOpened && !canClaim;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () {
            if (isOpened) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    '🎁 Bạn đã mở phần thưởng này rồi!',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              return;
            }
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                title: Row(
                  children: [
                    const Icon(
                      Icons.card_giftcard_rounded,
                      color: Color(0xFFDC2626),
                      size: 28,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        canClaim ? 'Phần thưởng cho bạn' : 'Phần thưởng chưa mở',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                content: Text(
                  canClaim
                      ? 'Tuyệt vời! Bấm nút bên dưới để nhận ngay +50 Gems & +30 XP !'
                      : 'Hoàn thành chặng ngay trước đó để mở khóa hộp quà +50 Gems & +30 XP!',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                actions: [
                  if (canClaim)
                    DuoButton(
                      text: 'Nhận 50 kim cương',
                      height: 44,
                      variant: DuoButtonVariant.primaryGreen,
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        AudioService().playCelebrationFanfare();
                        ref
                            .read(curriculumProvider.notifier)
                            .markChestOpened(node.id);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '🎉 Đã mở phần thưởng! +50 Gems & +30 XP!',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            backgroundColor: AppColors.green,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    )
                  else
                    DuoButton(
                      text: 'ĐÃ HIỂU',
                      height: 42,
                      variant: DuoButtonVariant.primaryGreen,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                ],
              ),
            );
          },
          child: Container(
            width: 58,
            height: 54,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isOpened
                    ? const [Color(0xFFD1D5DB), Color(0xFF9CA3AF)]
                    : (canClaim
                          ? const [Color(0xFFEF4444), Color(0xFFDC2626)]
                          : const [Color(0xFFD1D5DB), Color(0xFF9CA3AF)]),
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: canClaim ? const Color(0xFFFDE047) : Colors.white,
                width: 2.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: isLocked || isOpened
                      ? const Color(0xFF6B7280)
                      : const Color(0xFF18533F),
                  offset: const Offset(0, 5),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Icon(
              isOpened ? Icons.lock_open_rounded : Icons.card_giftcard_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
        const SizedBox(height: 5),
        _buildLabelChip(
          isOpened ? 'Đã nhận quà' : (canClaim ? 'Nhận 50 kim cương' : node.title),
          isHighlighted: canClaim,
          isGray: isLocked || isOpened,
        ),
      ],
    );
  }

  Widget _buildLabelChip(
    String label, {
    bool isHighlighted = false,
    bool isGray = false,
  }) => Text(
    label,
    textAlign: TextAlign.center,
    style: TextStyle(
      fontFamily: 'CapySans',
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: isHighlighted ? AppColors.green : AppColors.textMedium,
    ),
  );

  void _showLockedNotice(BuildContext context, String title) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '🔒 Hãy hoàn thành chặng trước đó để mở khóa "$title"!',
          style: TextStyle(fontFamily: 'CapySans', fontWeight: FontWeight.w700),
        ),
        backgroundColor: AppColors.textDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
