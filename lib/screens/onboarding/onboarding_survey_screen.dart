import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/duo_progress_bar.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../models/survey_result.dart';
import 'generating_roadmap_screen.dart';

class OnboardingSurveyScreen extends StatefulWidget {
  const OnboardingSurveyScreen({super.key});

  @override
  State<OnboardingSurveyScreen> createState() => _OnboardingSurveyScreenState();
}

class _OnboardingSurveyScreenState extends State<OnboardingSurveyScreen> {
  int _currentStep = 0; // 0, 1, 2, 3 (4 steps)

  // Step 1: Learning Goal
  String? _selectedGoal;
  final List<Map<String, dynamic>> _goals = [
    {
      'title': 'Giao tiếp phản xạ',
      'subtitle': 'Tự tin nói tiếng Anh đời sống, phát âm chuẩn tự nhiên',
      'icon': Icons.chat_bubble_rounded,
      'color': AppColors.green,
    },
    {
      'title': 'Tiếng Anh chuyên ngành IT / Công việc',
      'subtitle': 'Daily standup, code review, viết email, phỏng vấn tech',
      'icon': Icons.code_rounded,
      'color': AppColors.blue,
    },
    {
      'title': 'Du lịch & Đời sống',
      'subtitle': 'Sân bay, khách sạn, nhà hàng, hỏi đường khi ra nước ngoài',
      'icon': Icons.flight_takeoff_rounded,
      'color': AppColors.orange,
    },
    {
      'title': 'Luyện thi & Học thuật',
      'subtitle': 'Mở rộng vốn từ vựng học thuật và cấu trúc ngữ pháp khó',
      'icon': Icons.school_rounded,
      'color': AppColors.purple,
    },
  ];

  // Step 2: Proficiency Level & Quick Quiz
  String? _selectedLevel;
  final List<Map<String, String>> _levels = [
    {
      'code': 'A1',
      'label': 'Mới bắt đầu',
      'desc': 'Chưa biết nhiều hoặc mất gốc',
    },
    {
      'code': 'A2',
      'label': 'Cơ bản',
      'desc': 'Hiểu các câu giao tiếp ngắn đơn giản',
    },
    {
      'code': 'B1',
      'label': 'Trung cấp',
      'desc': 'Tự tin trao đổi các chủ đề quen thuộc',
    },
    {
      'code': 'B2',
      'label': 'Khá',
      'desc': 'Giao tiếp trôi chảy trong công việc & tài liệu',
    },
  ];

  String? _selectedQuizAnswer;
  bool _quizChecked = false;
  final String _correctQuizAnswer = 'had';

  // Step 3: Interests (Multi-select)
  final Set<String> _selectedInterests = {'Coding & Tech', 'Coffee & Food'};
  final List<Map<String, dynamic>> _interestsList = [
    {'name': 'Coding & Tech', 'icon': Icons.computer_rounded, 'emoji': '💻'},
    {'name': 'Coffee & Food', 'icon': Icons.local_cafe_rounded, 'emoji': '☕'},
    {'name': 'Gaming', 'icon': Icons.sports_esports_rounded, 'emoji': '🎮'},
    {
      'name': 'Movies & Music',
      'icon': Icons.movie_creation_rounded,
      'emoji': '🎬',
    },
    {
      'name': 'Travel & Culture',
      'icon': Icons.travel_explore_rounded,
      'emoji': '✈️',
    },
    {
      'name': 'Sports & Fitness',
      'icon': Icons.fitness_center_rounded,
      'emoji': '⚽',
    },
  ];

  // Step 4: Daily Commitment
  String? _selectedCommitment = '15 phút/ngày';
  final List<Map<String, String>> _commitments = [
    {
      'time': '10 phút/ngày',
      'title': 'Thư thả',
      'sub': 'Tích tiểu thành đại, dễ duy trì',
    },
    {
      'time': '15 phút/ngày',
      'title': 'Đều đặn (Đề xuất)',
      'sub': 'Cân bằng hoàn hảo mỗi ngày',
    },
    {
      'time': '30 phút/ngày',
      'title': 'Bứt phá',
      'sub': 'Tiến bộ vượt bậc trong 30 ngày',
    },
  ];

  bool get _canProceed {
    switch (_currentStep) {
      case 0:
        return _selectedGoal != null;
      case 1:
        return _selectedLevel != null;
      case 2:
        return _selectedInterests.isNotEmpty;
      case 3:
        return _selectedCommitment != null;
      default:
        return false;
    }
  }

  void _onNext() {
    if (!_canProceed) return;
    HapticFeedback.mediumImpact();

    if (_currentStep < 3) {
      setState(() {
        _currentStep++;
      });
    } else {
      // Complete Survey -> Go to GeneratingRoadmapScreen
      final survey = SurveyResult(
        learningGoal: _selectedGoal ?? 'Giao tiếp phản xạ',
        proficiencyLevel: _selectedLevel ?? 'B1',
        interests: _selectedInterests.toList(),
        dailyCommitment: _selectedCommitment ?? '15 phút/ngày',
        quizAnswerCorrect: _selectedQuizAnswer == _correctQuizAnswer,
      );

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => GeneratingRoadmapScreen(surveyResult: survey),
        ),
      );
    }
  }

  void _onBack() {
    if (_currentStep > 0) {
      setState(() {
        _currentStep--;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_currentStep + 1) / 4.0;

    return FocusFrame(
      maxWidth: 620,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              // Top Bar with Back Button & Duolingo Progress Bar
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    if (_currentStep > 0)
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: AppColors.textMedium,
                        ),
                        onPressed: _onBack,
                      )
                    else
                      const SizedBox(width: 48),
                    Expanded(
                      child: DuoProgressBar(
                        progress: progress,
                        height: 14,
                        progressColor: AppColors.green,
                        backgroundColor: const Color(0xFFE5E5E5),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '${_currentStep + 1}/4',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textMedium,
                      ),
                    ),
                  ],
                ),
              ),

              // Step Content
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Capy Mascot Dialogue Header
                      _buildMascotHeader(),

                      const SizedBox(height: 20),

                      // Body per Step
                      if (_currentStep == 0) _buildStep1Goals(),
                      if (_currentStep == 1) _buildStep2Proficiency(),
                      if (_currentStep == 2) _buildStep3Interests(),
                      if (_currentStep == 3) _buildStep4Commitment(),

                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),

              // Bottom Sticky Continue Button
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: AppColors.cardBorder, width: 1),
                  ),
                ),
                child: DuoButton(
                  text: _currentStep == 3
                      ? 'HOÀN TẤT & TẠO LỘ TRÌNH 🚀'
                      : 'TIẾP TỤC →',
                  height: 54,
                  fontSize: 16,
                  variant: _canProceed
                      ? DuoButtonVariant.primaryGreen
                      : DuoButtonVariant.ghost,
                  onPressed: _canProceed ? _onNext : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMascotHeader() {
    String message = '';
    MascotState state = MascotState.idle;

    switch (_currentStep) {
      case 0:
        message = 'Chào bạn! Mục tiêu chính của bạn khi học tiếng Anh là gì?';
        state = MascotState.idle;
        break;
      case 1:
        message =
            'Trình độ hiện tại của bạn thế nào? Hãy thử làm câu đố nhỏ nhé!';
        state = MascotState.encouraging;
        break;
      case 2:
        message =
            'Bạn có sở thích gì? AI sẽ lồng ghép nội dung bạn thích vào từng bài học!';
        state = MascotState.listening;
        break;
      case 3:
        message =
            'Cam kết nhỏ mỗi ngày sẽ tạo nên kết quả lớn. Bạn sẵn sàng bao nhiêu phút?';
        state = MascotState.celebrating;
        break;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Hero(
          tag: 'capy_mascot',
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: const Color(0xFFF6FBF0),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.greenLight, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                'assets/images/app_logo.png',
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    CapyMascotWidget(state: state, size: 65),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DuoCard(
            borderRadius: 18,
            padding: const EdgeInsets.all(14),
            borderColor: AppColors.cardBorder,
            child: Text(
              message,
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
                height: 1.3,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // STEP 1: GOALS
  Widget _buildStep1Goals() {
    return Column(
      children: _goals.map((goal) {
        final isSelected = _selectedGoal == goal['title'];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DuoCard(
            onTap: () {
              setState(() => _selectedGoal = goal['title']);
              HapticFeedback.lightImpact();
            },
            borderRadius: 18,
            borderColor: isSelected ? AppColors.green : AppColors.cardBorder,
            shadowColor: isSelected
                ? AppColors.greenShadow
                : AppColors.cardShadow,
            backgroundColor: isSelected
                ? const Color(0xFFF4FDF0)
                : Colors.white,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: (goal['color'] as Color).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    goal['icon'] as IconData,
                    color: goal['color'] as Color,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        goal['title'] as String,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: isSelected
                              ? AppColors.greenShadow
                              : AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        goal['subtitle'] as String,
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
                if (isSelected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.green,
                    size: 24,
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  // STEP 2: PROFICIENCY & QUICK QUIZ
  Widget _buildStep2Proficiency() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'CHỌN TRÌNH ĐỘ TỰ ĐÁNH GIÁ:',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: AppColors.textMedium,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 10),

        ..._levels.map((lvl) {
          final isSelected = _selectedLevel == lvl['code'];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DuoCard(
              onTap: () {
                setState(() => _selectedLevel = lvl['code']);
                HapticFeedback.lightImpact();
              },
              borderRadius: 16,
              borderColor: isSelected ? AppColors.blue : AppColors.cardBorder,
              shadowColor: isSelected
                  ? AppColors.blueShadow
                  : AppColors.cardShadow,
              backgroundColor: isSelected
                  ? const Color(0xFFF0F8FF)
                  : Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.blue
                          : const Color(0xFFF0F0F0),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      lvl['code']!,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: isSelected ? Colors.white : AppColors.textDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lvl['label']!,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                        Text(
                          lvl['desc']!,
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 12,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.blue,
                      size: 22,
                    ),
                ],
              ),
            ),
          );
        }),

        const SizedBox(height: 16),

        // Quick Verification Quiz Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEA),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.yellow, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.bolt_rounded,
                    color: AppColors.orange,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Câu hỏi xác thực nhanh (Bonus XP):',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: AppColors.orangeShadow,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '"If I ___ more time, I would write unit tests."',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ['have', 'had', 'will have', 'having'].map((opt) {
                  final isChosen = _selectedQuizAnswer == opt;
                  final isCorrect = opt == _correctQuizAnswer;

                  Color chipBg = Colors.white;
                  Color chipBorder = AppColors.cardBorder;
                  if (_quizChecked) {
                    if (isCorrect) {
                      chipBg = AppColors.greenLight;
                      chipBorder = AppColors.green;
                    } else if (isChosen) {
                      chipBg = AppColors.redLight;
                      chipBorder = AppColors.red;
                    }
                  } else if (isChosen) {
                    chipBg = AppColors.yellowLight;
                    chipBorder = AppColors.orange;
                  }

                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedQuizAnswer = opt;
                        _quizChecked = true;
                      });
                      HapticFeedback.lightImpact();
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: chipBorder, width: 1),
                      ),
                      child: Text(
                        opt,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // STEP 3: INTERESTS (MULTI-SELECT)
  Widget _buildStep3Interests() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'CHỌN CÁC CHỦ ĐỀ YÊU THÍCH (Chọn nhiều):',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: AppColors.textMedium,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 14),

        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _interestsList.map((item) {
            final name = item['name'] as String;
            final isSelected = _selectedInterests.contains(name);

            return InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                setState(() {
                  if (isSelected) {
                    if (_selectedInterests.length > 1) {
                      _selectedInterests.remove(name);
                    }
                  } else {
                    _selectedInterests.add(name);
                  }
                });
              },
              borderRadius: BorderRadius.circular(18),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFFF4FDF0) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isSelected ? AppColors.green : AppColors.cardBorder,
                    width: isSelected ? 2.5 : 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isSelected
                          ? AppColors.greenShadow
                          : AppColors.cardShadow,
                      offset: const Offset(0, 3),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item['emoji'] as String,
                      style: const TextStyle(fontSize: 18),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      name,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: isSelected
                            ? AppColors.greenShadow
                            : AppColors.textDark,
                      ),
                    ),
                    if (isSelected) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.check_rounded,
                        color: AppColors.green,
                        size: 18,
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // STEP 4: TIME COMMITMENT
  Widget _buildStep4Commitment() {
    return Column(
      children: _commitments.map((cmt) {
        final isSelected = _selectedCommitment == cmt['time'];
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: DuoCard(
            onTap: () {
              setState(() => _selectedCommitment = cmt['time']);
              HapticFeedback.lightImpact();
            },
            borderRadius: 18,
            borderColor: isSelected ? AppColors.orange : AppColors.cardBorder,
            shadowColor: isSelected
                ? AppColors.orangeShadow
                : AppColors.cardShadow,
            backgroundColor: isSelected
                ? const Color(0xFFFFF9E5)
                : Colors.white,
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.orange
                        : const Color(0xFFF5F5F5),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.timer_rounded,
                    color: isSelected ? Colors.white : AppColors.textMedium,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cmt['time']!,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: isSelected
                              ? AppColors.orangeShadow
                              : AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${cmt['title']!} • ${cmt['sub']!}',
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
                if (isSelected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.orange,
                    size: 24,
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
