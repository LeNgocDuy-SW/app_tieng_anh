import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../providers/curriculum_provider.dart';
import '../../providers/user_stats_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../providers/learning_progress_provider.dart';
import '../../providers/challenge_history_provider.dart';
import '../../services/audio_service.dart';
import '../../services/auth_service.dart';
import '../../services/curriculum_generator_service.dart';
import '../main_navigation_screen.dart';
import '../onboarding/onboarding_survey_screen.dart';
import 'register_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final bool isFirstTimeFlow;

  const LoginScreen({super.key, this.isFirstTimeFlow = false});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _loginError;

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _navigateAfterAuth() async {
    // Reload this account's saved stats & roadmap progress!
    await ref.read(userStatsProvider.notifier).reloadForCurrentUser();
    await ref.read(vocabularyProvider.notifier).reloadForCurrentUser();
    await ref.read(learningProgressProvider.notifier).reloadForCurrentUser();
    await ref.read(challengeHistoryProvider.notifier).reloadForCurrentUser();
    await ref.read(curriculumProvider.notifier).reloadForCurrentUser();

    final isRoadmapDone = await CurriculumGeneratorService.isRoadmapGenerated();
    AudioService().playSuccessChime();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => isRoadmapDone
            ? const MainNavigationScreen()
            : const OnboardingSurveyScreen(),
      ),
      (route) => false,
    );
  }

  Future<void> _handleLogin() async {
    HapticFeedback.mediumImpact();
    setState(() => _loginError = null);

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isLoading = true);

    final result = await AuthService.login(
      identifier: _identifierController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!result.isSuccess) {
      setState(() => _loginError = result.errorMessage);
      return;
    }

    await _navigateAfterAuth();
  }

  Future<void> _handleSocialLogin(String provider) async {
    HapticFeedback.mediumImpact();
    setState(() => _isLoading = true);
    await AuthService.loginSocial(provider);
    if (!mounted) return;
    setState(() => _isLoading = false);
    await _navigateAfterAuth();
  }

  void _openRegister() {
    HapticFeedback.lightImpact();
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RegisterScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return FocusFrame(
      maxWidth: 620,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              // 1. Top Bar: Back, Title, Help
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.cardBorder,
                            width: 1,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: AppColors.cardShadow,
                              offset: Offset(0, 3),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: AppColors.textDark,
                          size: 20,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'Đăng Nhập',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'CapySans',
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '💡 Tài khoản Demo nhanh: capy_learner / secret123456',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.cardBorder,
                            width: 1,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: AppColors.cardShadow,
                              offset: Offset(0, 3),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.help_outline_rounded,
                          color: AppColors.greenShadow,
                          size: 22,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        const SizedBox(height: 6),

                        // 2. Capy Mascot Avatar & Welcome Dialogue Bubble
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Stack(
                              children: [
                                Container(
                                  width: 60,
                                  height: 60,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF6FBF0),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.cardBorder,
                                      width: 1,
                                    ),
                                  ),
                                  child: ClipOval(
                                    child: Image.asset(
                                      'assets/images/app_logo.png',
                                      width: 60,
                                      height: 60,
                                      fit: BoxFit.contain,
                                      errorBuilder:
                                          (context, error, stackTrace) =>
                                              const CapyMascotWidget(
                                                size: 50,
                                                animate: false,
                                              ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: AppColors.orange,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.local_fire_department,
                                      color: Colors.white,
                                      size: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(width: 12),

                            Expanded(
                              child: DuoCard(
                                borderRadius: 18,
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.isFirstTimeFlow
                                          ? 'Chào mừng bạn mới! Hãy đăng nhập nhé!'
                                          : 'Chào mừng bạn quay lại! ✨',
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.textDark,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      widget.isFirstTimeFlow
                                          ? 'Chưa có tài khoản? Bấm Đăng ký ngay bên dưới!'
                                          : '🔥 Tiếp tục giữ vững chuỗi streak mỗi ngày!',
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.orangeShadow,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 18),

                        // 3. Form Card Container
                        DuoCard(
                          borderRadius: 22,
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_loginError != null) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  margin: const EdgeInsets.only(bottom: 14),
                                  decoration: BoxDecoration(
                                    color: AppColors.redLight,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.red,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Text(
                                    _loginError!,
                                    style: TextStyle(
                                      fontFamily: 'CapySans',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.redShadow,
                                    ),
                                  ),
                                ),
                              ],

                              // Field 1: Username or Phone
                              Text(
                                'Tên đăng nhập hoặc Số điện thoại',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _identifierController,
                                validator: (val) => (val ?? '').trim().isEmpty
                                    ? 'Vui lòng nhập tên đăng nhập hoặc SĐT'
                                    : null,
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textDark,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: AppColors.background,
                                  prefixIcon: const Icon(
                                    Icons.person_outline_rounded,
                                    color: AppColors.textLight,
                                    size: 20,
                                  ),
                                  hintText: 'Nhập username hoặc số điện thoại',
                                  hintStyle: TextStyle(
                                    fontFamily: 'CapySans',
                                    fontSize: 13,
                                    color: AppColors.textLight,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.cardBorder,
                                      width: 1.5,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.green,
                                      width: 1,
                                    ),
                                  ),
                                  errorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.red,
                                      width: 1.5,
                                    ),
                                  ),
                                  focusedErrorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.red,
                                      width: 1,
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 16),

                              // Field 2: Password
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Mật khẩu',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textDark,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    onTap: () {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            '🔑 Hãy liên hệ hỗ trợ hoặc tạo tài khoản mới nhé!',
                                          ),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    },
                                    child: Text(
                                      'Quên mật khẩu?',
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.greenShadow,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                validator: (val) => (val ?? '').isEmpty
                                    ? 'Vui lòng nhập mật khẩu'
                                    : null,
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textDark,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: AppColors.background,
                                  prefixIcon: const Icon(
                                    Icons.lock_outline_rounded,
                                    color: AppColors.textLight,
                                    size: 20,
                                  ),
                                  hintText: 'Nhập mật khẩu',
                                  hintStyle: TextStyle(
                                    fontFamily: 'CapySans',
                                    fontSize: 13,
                                    color: AppColors.textLight,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      color: AppColors.textLight,
                                      size: 20,
                                    ),
                                    onPressed: () {
                                      setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      );
                                    },
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.cardBorder,
                                      width: 1.5,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.green,
                                      width: 1,
                                    ),
                                  ),
                                  errorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.red,
                                      width: 1.5,
                                    ),
                                  ),
                                  focusedErrorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: AppColors.red,
                                      width: 1,
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 20),

                              // LOG IN BUTTON
                              DuoButton(
                                text: 'ĐĂNG NHẬP (LOG IN)',
                                height: 52,
                                fontSize: 16,
                                isLoading: _isLoading,
                                variant: DuoButtonVariant.primaryGreen,
                                onPressed: _handleLogin,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // 4. OR LOG IN WITH Divider
                        Row(
                          children: [
                            const Expanded(
                              child: Divider(
                                color: AppColors.cardBorder,
                                thickness: 1.5,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                'HOẶC ĐĂNG NHẬP VỚI',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textLight,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Expanded(
                              child: Divider(
                                color: AppColors.cardBorder,
                                thickness: 1.5,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // 5. Social Login Buttons (Google, Apple, Facebook)
                        Row(
                          children: [
                            Expanded(
                              child: _buildSocialButton(
                                child: const Text(
                                  'G',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 20,
                                    color: Color(0xFFEA4335),
                                  ),
                                ),
                                onTap: () => _handleSocialLogin('Google'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildSocialButton(
                                child: const Icon(
                                  Icons.apple_rounded,
                                  color: Colors.black,
                                  size: 26,
                                ),
                                onTap: () => _handleSocialLogin('Apple'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildSocialButton(
                                child: const Icon(
                                  Icons.facebook_rounded,
                                  color: Color(0xFF1877F2),
                                  size: 26,
                                ),
                                onTap: () => _handleSocialLogin('Facebook'),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 24),

                        // 6. Footer: Don't have an account? SIGN UP -> RegisterScreen
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Chưa có tài khoản? ',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textMedium,
                              ),
                            ),
                            GestureDetector(
                              onTap: _openRegister,
                              child: Text(
                                'ĐĂNG KÝ NGAY',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.greenShadow,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSocialButton({
    required Widget child,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder, width: 1),
          boxShadow: const [
            BoxShadow(
              color: AppColors.cardShadow,
              offset: Offset(0, 3),
              blurRadius: 12,
            ),
          ],
        ),
        child: Center(child: child),
      ),
    );
  }
}
