import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../core/widgets/duo_progress_bar.dart';
import '../../models/survey_result.dart';
import '../../providers/curriculum_provider.dart';
import '../../services/curriculum_generator_service.dart';
import '../main_navigation_screen.dart';

class GeneratingRoadmapScreen extends ConsumerStatefulWidget {
  final SurveyResult surveyResult;

  const GeneratingRoadmapScreen({super.key, required this.surveyResult});

  @override
  ConsumerState<GeneratingRoadmapScreen> createState() =>
      _GeneratingRoadmapScreenState();
}

class _GeneratingRoadmapScreenState
    extends ConsumerState<GeneratingRoadmapScreen> {
  int _currentStepIndex = 0;
  double _progress = 0.15;
  Timer? _timer;

  final List<String> _statusMessages = [
    'Đang phân tích trình độ và mục tiêu của bạn...',
    'Đang thiết kế bản đồ học tập cá nhân hóa...',
    'Đang chuẩn bị bộ Flashcard và kịch bản nhập vai AI...',
    'Sắp hoàn tất! Đang đóng gói dữ liệu ngoại tuyến...',
  ];

  @override
  void initState() {
    super.initState();
    _startTicker();
    _generateRoadmap();
  }

  void _startTicker() {
    _timer = Timer.periodic(const Duration(milliseconds: 1300), (timer) {
      if (mounted) {
        setState(() {
          if (_currentStepIndex < _statusMessages.length - 1) {
            _currentStepIndex++;
            _progress =
                (_currentStepIndex + 1) / (_statusMessages.length + 0.5);
          }
        });
      }
    });
  }

  Future<void> _generateRoadmap() async {
    try {
      // Minimum display time for lovely UI delight (2.8 seconds)
      final futureGen = CurriculumGeneratorService.generateInitialRoadmap(
        widget.surveyResult,
      );
      final futureDelay = Future.delayed(const Duration(milliseconds: 3200));

      final results = await Future.wait([futureGen, futureDelay]);
      final curriculum = results[0];

      if (!mounted) return;

      // Update curriculum provider
      ref.read(curriculumProvider.notifier).setCurriculum(curriculum);

      setState(() {
        _progress = 1.0;
        _currentStepIndex = _statusMessages.length - 1;
      });

      await Future.delayed(const Duration(milliseconds: 500));

      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainNavigationScreen()),
          (route) => false,
        );
      }
    } catch (_) {
      // Safe fallback
      if (mounted) {
        final fallback = CurriculumGeneratorService.getFallbackCurriculum(
          widget.surveyResult,
        );
        ref.read(curriculumProvider.notifier).setCurriculum(fallback);
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainNavigationScreen()),
          (route) => false,
        );
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusFrame(
      maxWidth: 620,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),

                // Animated Mascot in celebrating or listening mode
                const CapyMascotWidget(
                  state: MascotState.celebrating,
                  size: 150,
                ),

                const SizedBox(height: 36),

                Text(
                  'Capy Lingo AI',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppColors.greenShadow,
                  ),
                ),

                const SizedBox(height: 12),

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(
                    _statusMessages[_currentStepIndex],
                    key: ValueKey<int>(_currentStepIndex),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textDark,
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // Progress bar
                DuoProgressBar(
                  progress: _progress,
                  height: 16,
                  progressColor: AppColors.green,
                  backgroundColor: const Color(0xFFE5E5E5),
                ),

                const SizedBox(height: 14),

                Text(
                  'Generate Once • Run Offline 100%',
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textLight,
                    letterSpacing: 0.5,
                  ),
                ),

                const Spacer(),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.bolt_rounded,
                        color: AppColors.yellowShadow,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'AI đang cá nhân hóa: ${widget.surveyResult.learningGoal}',
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
