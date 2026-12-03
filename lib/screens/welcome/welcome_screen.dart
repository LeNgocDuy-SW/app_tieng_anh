import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../core/widgets/duo_button.dart';
import '../../services/auth_service.dart';
import '../auth/login_screen.dart';
import '../onboarding/onboarding_survey_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _opening = false;
  Future<void> _start() async {
    if (_opening) return;
    setState(() => _opening = true);
    final loggedIn = await AuthService.isLoggedIn();
    if (!mounted) return;
    setState(() => _opening = false);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => loggedIn
            ? const OnboardingSurveyScreen()
            : const LoginScreen(isFirstTimeFlow: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          return SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 44 : 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 22),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: BrandMark(),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Bật hoặc giảm chuyển động',
                              onPressed: () => setState(
                                () => AppMotion.setEnabled(!AppMotion.enabled.value),
                              ),
                              icon: Icon(
                                AppMotion.enabled.value
                                    ? Icons.motion_photos_on_outlined
                                    : Icons.motion_photos_off_outlined,
                                color: AppColors.textMedium,
                                size: 22,
                              ),
                            ),
                            const Text(
                              'EN / VI',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: wide ? 56 : 24),
                      AppEntrance(
                        child: wide
                            ? Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _headline(true),
                                        const SizedBox(height: 30),
                                        SizedBox(width: 320, child: _actions()),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 46),
                                  Expanded(child: _scene(false)),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _headline(false),
                                  const SizedBox(height: 26),
                                  _scene(true),
                                  const SizedBox(height: 26),
                                  _actions(),
                                ],
                              ),
                      ),
                      SizedBox(height: wide ? 64 : 32),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final horizontal = constraints.maxWidth > 640;
                          final tiles = [
                            _feature(
                              Icons.route_rounded,
                              'Lộ trình của riêng bạn',
                              'Học đúng trình độ, tiến theo mục tiêu.',
                              AppColors.green,
                              AppColors.greenBackground,
                            ),
                            _feature(
                              Icons.graphic_eq_rounded,
                              'Nói nhiều, tự tin hơn',
                              'Thực hành cùng Capy qua hội thoại.',
                              AppColors.blue,
                              AppColors.blueLight,
                            ),
                            _feature(
                              Icons.style_rounded,
                              'Từ mới ở lại lâu hơn',
                              'Ôn tập nhẹ nhàng qua từng bài ngắn.',
                              AppColors.orange,
                              AppColors.orangeLight,
                            ),
                          ];
                          return horizontal
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (int i = 0; i < 3; i++) ...[
                                      if (i > 0) const SizedBox(width: 16),
                                      Expanded(child: tiles[i]),
                                    ],
                                  ],
                                )
                              : Column(
                                  children: [
                                    for (final tile in tiles)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 12,
                                        ),
                                        child: tile,
                                      ),
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 26),
                      const Center(
                        child: Text(
                          'Học thật thoải mái. Tiến bộ thật mỗi ngày.',
                          style: TextStyle(
                            fontFamily: 'CapySans',
                            fontSize: 12,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _headline(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.greenBackground,
          borderRadius: BorderRadius.circular(30),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 14, color: AppColors.green),
            SizedBox(width: 6),
            Text(
              'Người bạn học tiếng Anh của bạn',
              style: TextStyle(
                fontFamily: 'CapySans',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.greenShadow,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      Text(
        'Thêm một từ.',
        style: TextStyle(
          fontFamily: 'CapySans',
          fontSize: wide ? 53 : 35,
          letterSpacing: wide ? -1.8 : -1,
          height: 1.14,
          fontWeight: FontWeight.w900,
          color: AppColors.forest,
        ),
      ),
      Text(
        'Tự tin thêm\nmột chút.',
        style: TextStyle(
          fontFamily: 'CapySans',
          fontSize: wide ? 62 : 43,
          letterSpacing: -1.8,
          height: 1.08,
          fontWeight: FontWeight.w900,
          color: AppColors.green,
        ),
      ),
      const SizedBox(height: 22),
      const Text(
        'Luyện nói, khám phá từ mới và xây thói quen học tiếng Anh. Có Capy đồng hành, bạn cứ thoải mái bắt đầu.',
        style: TextStyle(
          fontFamily: 'CapySans',
          fontSize: 15,
          height: 1.7,
          color: AppColors.textMedium,
        ),
      ),
    ],
  );

  Widget _actions() => Column(
    children: [
      DuoButton(
        text: 'Bắt đầu hành trình',
        icon: Icons.arrow_forward_rounded,
        height: 54,
        isLoading: _opening,
        onPressed: _start,
      ),
      const SizedBox(height: 12),
      DuoButton(
        text: 'Mình đã có tài khoản',
        height: 50,
        variant: DuoButtonVariant.secondaryWhite,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const LoginScreen())),
      ),
    ],
  );

  Widget _scene(bool compact) => AspectRatio(
    aspectRatio: compact ? 1.5 : 1.0,
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFE0F5EB), Color(0xFFDCEBFF)],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: w * .1,
                top: h * .18,
                child: Container(
                  width: w * .8,
                  height: w * .8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: .38),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .6),
                      width: 18,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: w * .17,
                bottom: compact ? 0 : h * .16,
                child: CapyMascotWidget(size: compact ? h * .9 : w * .70),
              ),
              Positioned(
                left: 20,
                top: 20,
                child: _speech(
                  'Hello, new world!',
                  Icons.waving_hand_rounded,
                  AppColors.orange,
                ),
              ),
              if (!compact)
                Positioned(
                  right: 18,
                  top: h * .34,
                  child: _speech(
                    'Let’s talk!',
                    Icons.graphic_eq_rounded,
                    AppColors.blue,
                  ),
                ),
              Positioned(
                left: compact ? null : 24,
                right: 20,
                bottom: 20,
                child: Container(
                  padding: EdgeInsets.all(compact ? 10 : 16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .95),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.blue.withValues(alpha: .08),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.greenBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.favorite_rounded,
                          color: AppColors.green,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Có Capy ở đây!',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (!compact)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'Sai một chút cũng không sao.',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 12,
                                  color: AppColors.textMedium,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _speech(String text, IconData icon, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      boxShadow: [
        BoxShadow(
          color: AppColors.forest.withValues(alpha: .06),
          blurRadius: 18,
          offset: const Offset(0, 5),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 17),
        const SizedBox(width: 7),
        Text(
          text,
          style: const TextStyle(
            fontFamily: 'CapySans',
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _feature(
    IconData icon,
    String title,
    String subtitle,
    Color color,
    Color bg,
  ) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 12,
                  height: 1.5,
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
