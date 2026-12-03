import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/app_chrome.dart';
import '../core/widgets/capy_mascot.dart';
import '../core/widgets/duo_button.dart';
import '../core/widgets/duo_card.dart';
import '../core/widgets/top_stats_bar.dart';
import '../providers/user_stats_provider.dart';
import 'home/home_map_screen.dart';
import 'vocab/vocab_srs_screen.dart';
import 'chat/ai_roleplay_screen.dart';
import 'translator/translator_screen.dart';
import 'profile/profile_screen.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({super.key});
  @override
  ConsumerState<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  final Set<int> _visited = {0};
  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  static const _labels = [
    'Hành trình',
    'Từ vựng',
    'Luyện nói',
    'Dịch',
    'Hồ sơ',
  ];
  static const _icons = [
    Icons.grid_view_rounded,
    Icons.style_outlined,
    Icons.forum_outlined,
    Icons.translate_rounded,
    Icons.person_outline_rounded,
  ];
  final _screens = const [
    HomeMapScreen(),
    VocabSrsScreen(),
    AiRoleplayScreen(),
    TranslatorScreen(),
    ProfileScreen(),
  ];
  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _visited.add(index);
      _currentIndex = index;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _transition.value = 1;
    } else {
      _transition.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(userStatsProvider);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final showAside = MediaQuery.sizeOf(context).width >= 1320;
    final content = Column(
      children: [
        TopStatsBar(
          streak: stats.streak,
          gems: stats.gems,
          hearts: stats.hearts,
          maxHearts: stats.maxHearts,
          onStreakTap: () => _notice(
            'Bạn đã học liên tiếp ${stats.streak} ngày. Tiếp tục nhé!',
          ),
          onGemsTap: () => _notice(
            'Bạn có ${stats.gems} kim cương. Hoàn thành bài học để nhận thêm.',
          ),
          onHeartsTap: () => _notice(
            'Còn ${stats.hearts}/${stats.maxHearts} năng lượng cho hành trình hôm nay.',
          ),
        ),
        Expanded(
          child: FadeTransition(
            opacity: _transition.drive(
              Tween<double>(
                begin: .72,
                end: 1,
              ).chain(CurveTween(curve: Curves.easeOutCubic)),
            ),
            child: IndexedStack(
              index: _currentIndex,
              children: List.generate(
                _screens.length,
                (index) => TickerMode(
                  enabled: index == _currentIndex,
                  child: _visited.contains(index) ? _screens[index] : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      body: Row(
        children: [
          if (wide) _sidebar(),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: content),
                    if (showAside)
                      SizedBox(
                        width: 300,
                        child: _aside(
                          stats.completedLessonIds.length,
                          stats.totalXp,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide ? null : _bottomBar(),
    );
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget _sidebar() => Container(
    width: 220,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: AppColors.cardBorder)),
    ),
    child: SafeArea(
      child: LayoutBuilder(builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: (constraints.maxHeight - 40).clamp(0, double.infinity)),
          child: IntrinsicHeight(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 12, bottom: 40),
              child: BrandMark(size: 24),
            ),
            Text(
              'KHÔNG GIAN HỌC TẬP',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 10,
                letterSpacing: 1.5,
                color: AppColors.textMedium,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 18),
            for (int i = 0; i < _labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _destination(i, true),
              ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.greenBackground,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.eco_outlined,
                    color: AppColors.green,
                    size: 26,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Học một chút, vui cả ngày.',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Một chút mỗi ngày.\nMột phiên bản tự tin hơn.',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 13,
                      height: 1.6,
                      color: AppColors.textMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'GROW A LITTLE, EVERY DAY.',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 9,
                letterSpacing: 1.3,
                color: AppColors.textLight,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        )),
      ),
    )),
    ),
  );

  Widget _destination(int index, bool rail) {
    final selected = _currentIndex == index;
    return Semantics(
      selected: selected,
      button: true,
      label: _labels[index],
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _select(index),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            padding: EdgeInsets.symmetric(
              horizontal: rail ? 16 : 2,
              vertical: rail ? 15 : 10,
            ),
            decoration: BoxDecoration(
              color: selected ? AppColors.greenBackground : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: rail
                ? Row(
                    children: [
                      Icon(
                        _icons[index],
                        size: 22,
                        color: selected ? AppColors.green : AppColors.textMedium,
                      ),
                      const SizedBox(width: 13),
                      Text(
                        _labels[index],
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 15,
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: selected ? AppColors.green : AppColors.textMedium,
                        ),
                      ),
                      if (selected) ...[
                        const Spacer(),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AppColors.green,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _icons[index],
                        size: 23,
                        color: selected ? AppColors.green : AppColors.textMedium,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _labels[index],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w900
                              : FontWeight.w600,
                          color: selected ? AppColors.green : AppColors.textMedium,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppColors.cardBorder)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
        child: Row(
          children: List.generate(
            5,
            (i) => Expanded(child: _destination(i, false)),
          ),
        ),
      ),
    ),
  );

  Widget _aside(int completed, int xp) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Góc nhỏ của bạn',
          style: TextStyle(
            fontFamily: 'CapySans',
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 20),
        DuoCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.emoji_events_rounded,
                    color: AppColors.orange,
                    size: 24,
                  ),
                  SizedBox(width: 9),
                  Text(
                    'Bạn đang tiến bộ!',
                    style: TextStyle(
                      fontFamily: 'CapySans',
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$completed',
                          style: const TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: AppColors.green,
                          ),
                        ),
                        const Text(
                          'Bài hoàn thành',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 11,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$xp',
                          style: const TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: AppColors.blue,
                          ),
                        ),
                        const Text(
                          'Điểm tích lũy',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 11,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        DuoCard(
          backgroundColor: const Color(0xFFFFF1DF),
          borderColor: const Color(0xFFFFE3BF),
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: CapyMascotWidget(size: 155, animate: false)),
              const SizedBox(height: 20),
              const Text(
                'Capy đang chờ bạn!',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
              const SizedBox(height: 9),
              const Text(
                'Một cuộc trò chuyện nhỏ, thêm một chút tự tin.',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 13,
                  height: 1.6,
                  color: AppColors.textMedium,
                ),
              ),
              const SizedBox(height: 20),
              DuoButton(
                text: 'Cùng Capy luyện nói',
                fontSize: 12,
                icon: Icons.mic_rounded,
                onPressed: () => _select(2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        DuoCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lightbulb_outline_rounded,
                color: AppColors.orange,
              ),
              const SizedBox(height: 12),
              const Text(
                'Thử đọc thành tiếng',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Đọc từ mới, đặt một câu và dùng nó trong cuộc trò chuyện tiếp theo.',
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 12,
                  height: 1.6,
                  color: AppColors.textMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
