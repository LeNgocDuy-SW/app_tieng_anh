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

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  String? _serverError;

  @override
  void dispose() {
    _usernameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    HapticFeedback.mediumImpact();
    setState(() => _serverError = null);

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isLoading = true);

    final result = await AuthService.register(
      username: _usernameController.text,
      phone: _phoneController.text,
      password: _passwordController.text,
      confirmPassword: _confirmPasswordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!result.isSuccess) {
      setState(() => _serverError = result.errorMessage);
      return;
    }

    // Reset state cleanly for the brand-new registered account
    ref.read(curriculumProvider.notifier).clearState();
    await ref.read(userStatsProvider.notifier).reloadForCurrentUser();
    await ref.read(vocabularyProvider.notifier).reloadForCurrentUser();
    await ref.read(learningProgressProvider.notifier).reloadForCurrentUser();
    await ref.read(challengeHistoryProvider.notifier).reloadForCurrentUser();
    AudioService().playSuccessChime();

    final isRoadmapDone = await CurriculumGeneratorService.isRoadmapGenerated();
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

  @override
  Widget build(BuildContext context) {
    return FocusFrame(
      maxWidth: 620,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              // 1. Top Bar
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
                        'Đăng Ký Tài Khoản',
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
                    const SizedBox(width: 40),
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
                        // 2. Capy Mascot Bubble
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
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
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      const CapyMascotWidget(
                                        size: 46,
                                        animate: false,
                                      ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DuoCard(
                                borderRadius: 18,
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Tạo tài khoản CapyLingo mới! ✨',
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.textDark,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Lưu tiến độ & thiết kế lộ trình AI riêng cho bạn!',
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
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // 3. Registration Form Card
                        DuoCard(
                          borderRadius: 22,
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_serverError != null) ...[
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
                                    _serverError!,
                                    style: TextStyle(
                                      fontFamily: 'CapySans',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.redShadow,
                                    ),
                                  ),
                                ),
                              ],

                              // Field 1: Username
                              _buildFieldLabel('Tên đăng nhập (Username)'),
                              const SizedBox(height: 6),
                              _buildValidatedTextField(
                                controller: _usernameController,
                                hintText: 'vd: capy_explorer',
                                icon: Icons.person_outline_rounded,
                                validator: (val) {
                                  final v = (val ?? '').trim();
                                  if (v.isEmpty) {
                                    return 'Vui lòng nhập tên đăng nhập';
                                  }
                                  if (v.length < 3) {
                                    return 'Tên đăng nhập tối thiểu 3 ký tự';
                                  }
                                  if (RegExp(r'\s').hasMatch(v)) {
                                    return 'Tên đăng nhập không chứa khoảng trắng';
                                  }
                                  return null;
                                },
                              ),

                              const SizedBox(height: 14),

                              // Field 2: Phone Number
                              _buildFieldLabel('Số điện thoại'),
                              const SizedBox(height: 6),
                              _buildValidatedTextField(
                                controller: _phoneController,
                                hintText: 'vd: 0912345678',
                                icon: Icons.phone_android_rounded,
                                keyboardType: TextInputType.phone,
                                validator: (val) {
                                  final v = (val ?? '').trim().replaceAll(
                                    RegExp(r'\s+'),
                                    '',
                                  );
                                  if (v.isEmpty) {
                                    return 'Vui lòng nhập số điện thoại';
                                  }
                                  if (!RegExp(r'^(\+?\d{9,12})$').hasMatch(v)) {
                                    return 'Số điện thoại không hợp lệ (9–12 chữ số)';
                                  }
                                  return null;
                                },
                              ),

                              const SizedBox(height: 14),

                              // Field 3: Password
                              _buildFieldLabel('Mật khẩu (Password)'),
                              const SizedBox(height: 6),
                              _buildValidatedTextField(
                                controller: _passwordController,
                                hintText: 'Tối thiểu 6 ký tự',
                                icon: Icons.lock_outline_rounded,
                                obscureText: _obscurePassword,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    color: AppColors.textLight,
                                    size: 20,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                                validator: (val) {
                                  if ((val ?? '').isEmpty) {
                                    return 'Vui lòng nhập mật khẩu';
                                  }
                                  if ((val ?? '').length < 6) {
                                    return 'Mật khẩu tối thiểu 6 ký tự';
                                  }
                                  return null;
                                },
                              ),

                              const SizedBox(height: 14),

                              // Field 4: Confirm Password
                              _buildFieldLabel('Xác nhận mật khẩu'),
                              const SizedBox(height: 6),
                              _buildValidatedTextField(
                                controller: _confirmPasswordController,
                                hintText: 'Nhập lại mật khẩu ở trên',
                                icon: Icons.lock_reset_rounded,
                                obscureText: _obscureConfirmPassword,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscureConfirmPassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    color: AppColors.textLight,
                                    size: 20,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscureConfirmPassword =
                                        !_obscureConfirmPassword,
                                  ),
                                ),
                                validator: (val) {
                                  if ((val ?? '').isEmpty) {
                                    return 'Vui lòng xác nhận mật khẩu';
                                  }
                                  if (val != _passwordController.text) {
                                    return 'Mật khẩu xác nhận không khớp';
                                  }
                                  return null;
                                },
                              ),

                              const SizedBox(height: 20),

                              DuoButton(
                                text: 'ĐĂNG KÝ & BẮT ĐẦU',
                                height: 52,
                                fontSize: 16,
                                isLoading: _isLoading,
                                variant: DuoButtonVariant.primaryGreen,
                                onPressed: _handleRegister,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 22),

                        // Footer: Already have account -> Login
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Đã có tài khoản? ',
                              style: TextStyle(
                                fontFamily: 'CapySans',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textMedium,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.of(context).pop(),
                              child: Text(
                                'ĐĂNG NHẬP',
                                style: TextStyle(
                                  fontFamily: 'CapySans',
                                  fontSize: 13,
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

  Widget _buildFieldLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'CapySans',
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: AppColors.textDark,
      ),
    );
  }

  Widget _buildValidatedTextField({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffixIcon,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      validator: validator,
      style: TextStyle(
        fontFamily: 'CapySans',
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: AppColors.textDark,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: AppColors.background,
        prefixIcon: Icon(icon, color: AppColors.textLight, size: 20),
        suffixIcon: suffixIcon,
        hintText: hintText,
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
          borderSide: const BorderSide(color: AppColors.cardBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.green, width: 1),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.red, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.red, width: 1),
        ),
      ),
    );
  }
}
