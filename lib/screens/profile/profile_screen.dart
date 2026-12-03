import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../models/user_stats.dart';
import '../../providers/curriculum_provider.dart';
import '../../providers/user_stats_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../providers/learning_progress_provider.dart';
import '../../providers/challenge_history_provider.dart';
import '../../services/auth_service.dart';
import '../../services/curriculum_generator_service.dart';
import '../../services/gemini_service.dart';
import '../welcome/welcome_screen.dart';
import '../practice/practice_hub_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late final Future<Map<String, String>?> _user = AuthService.getCurrentUser();
  bool _isUpdating = false;

  void _notice(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.redShadow : AppColors.forest,
      ),
    );
  }

  Future<void> _showAiKeyDialog() async {
    if (_isUpdating) return;
    final existingKey = await GeminiService.getApiKey() ?? '';
    if (!mounted) return;
    final controller = TextEditingController(text: existingKey);
    var hidden = true;
    final choice = await showDialog<({String key, bool regenerate})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          scrollable: true,
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: AppColors.green),
              SizedBox(width: 12),
              Expanded(child: Text('Lộ trình với Gemini')),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Kết nối Gemini để tạo bài học theo mục tiêu và sở thích của bạn. '
                  'Bạn vẫn có thể học với lộ trình có sẵn khi chưa kết nối.',
                  style: TextStyle(height: 1.5, color: AppColors.textMedium),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: controller,
                  obscureText: hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => updateDialog(() {}),
                  decoration: InputDecoration(
                    labelText: 'Gemini API key',
                    hintText: 'AIzaSy...',
                    suffixIcon: IconButton(
                      tooltip: hidden ? 'Hiện API key' : 'Ẩn API key',
                      onPressed: () => updateDialog(() => hidden = !hidden),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '“Lưu key” giữ nguyên lộ trình. “Lưu và tạo lại” thay thế lộ trình '
                  'hiện tại theo câu trả lời khảo sát đã lưu.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppColors.textMedium,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Đóng'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop((key: controller.text.trim(), regenerate: false)),
              child: Text(
                controller.text.trim().isEmpty ? 'Xóa key' : 'Lưu key',
              ),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(
                      dialogContext,
                    ).pop((key: controller.text.trim(), regenerate: true)),
              child: const Text('Lưu và tạo lại'),
            ),
          ],
        ),
      ),
    );
    // Let the route finish animating its text field out before disposal.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (choice == null || !mounted) return;
    try {
      await GeminiService.setApiKey(choice.key);
      if (!mounted) return;
      if (choice.regenerate) {
        await _regenerateRoadmap();
      } else {
        _notice(
          choice.key.isEmpty
              ? 'Đã xóa API key. Bạn có thể tiếp tục học với lộ trình có sẵn.'
              : 'Đã lưu Gemini API key.',
        );
      }
    } catch (_) {
      _notice('Chưa lưu được API key. Hãy thử lại.', error: true);
    }
  }

  Future<void> _regenerateRoadmap() async {
    if (_isUpdating) return;
    setState(() => _isUpdating = true);
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('Đang tạo hành trình mới'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CapyMascotWidget(state: MascotState.listening, size: 80),
              SizedBox(height: 20),
              LinearProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Capy đang chuẩn bị bài học, từ mới và các tình huống dành cho bạn.',
                style: TextStyle(height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
    String message;
    var failed = false;
    try {
      final survey =
          await CurriculumGeneratorService.getSavedSurveyResult() ??
          CurriculumGeneratorService.defaultSurvey;
      final curriculum =
          await CurriculumGeneratorService.generateInitialRoadmap(survey);
      if (!mounted) return;
      ref.read(curriculumProvider.notifier).setCurriculum(curriculum);
      final live = await CurriculumGeneratorService.isGeneratedByLiveAi();
      message = live
          ? 'Đã tạo ${curriculum.units.length} chương mới với Gemini. Bắt đầu học nhé!'
          : 'Đã chuẩn bị ${curriculum.units.length} chương có sẵn. Chưa kết nối được Gemini, bạn vẫn có thể học ngay.';
    } catch (_) {
      failed = true;
      message = 'Chưa tạo được lộ trình mới. Hãy kiểm tra kết nối rồi thử lại.';
    } finally {
      if (navigator.mounted) navigator.pop();
      if (mounted) setState(() => _isUpdating = false);
    }
    _notice(message, error: failed);
  }

  Future<void> _resetRoadmap() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.restart_alt_rounded, color: AppColors.orange),
        title: const Text('Bắt đầu một hành trình mới?'),
        content: const Text(
          'Lộ trình, câu trả lời khảo sát và tiến độ học hiện tại sẽ được đặt lại. '
          'Tài khoản của bạn vẫn được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Giữ hành trình'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Đặt lại lộ trình'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isUpdating = true);
    try {
      await CurriculumGeneratorService.resetRoadmap();
      if (!mounted) return;
      ref.read(curriculumProvider.notifier).clearState();
      ref.read(userStatsProvider.notifier).resetProgress();
      _goToWelcome();
    } catch (_) {
      _notice('Chưa đặt lại được lộ trình. Hãy thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _logout() async {
    setState(() => _isUpdating = true);
    try {
      await AuthService.logout();
      if (!mounted) return;
      await ref.read(vocabularyProvider.notifier).reloadForCurrentUser();
      await ref.read(learningProgressProvider.notifier).reloadForCurrentUser();
      await ref.read(challengeHistoryProvider.notifier).reloadForCurrentUser();
      if (mounted) _goToWelcome();
    } catch (_) {
      _notice('Chưa đăng xuất được. Hãy thử lại.', error: true);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  void _goToWelcome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(userStatsProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                eyebrow: 'MỖI NGÀY MỘT CHÚT TIẾN BỘ',
                title: 'Dấu ấn của bạn',
                subtitle: 'Nhìn lại những gì mình đã làm được.',
                icon: Icons.person_outline_rounded,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _identity(stats),
                    const SizedBox(height: 24),
                    _progress(stats),
                    const SizedBox(height: 24),
                    const PracticeHomeEntry(),
                    const SizedBox(height: 28),
                    _groupTitle(
                      'Không gian của bạn',
                      'Điều chỉnh để học thoải mái hơn.',
                    ),
                    const SizedBox(height: 12),
                    DuoCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          ValueListenableBuilder<bool>(
                            valueListenable: AppMotion.enabled,
                            builder: (context, enabled, _) =>
                                SwitchListTile.adaptive(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 8,
                                  ),
                                  secondary: _settingIcon(
                                    Icons.animation_rounded,
                                    AppColors.green,
                                    AppColors.greenBackground,
                                  ),
                                  title: const Text(
                                    'Chuyển động giao diện',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Hiệu ứng nhẹ khi chạm và chuyển màn.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.4,
                                        color: AppColors.textMedium,
                                      ),
                                    ),
                                  ),
                                  value: enabled,
                                  activeThumbColor: AppColors.green,
                                  onChanged: (value) =>
                                      AppMotion.setEnabled(value),
                                ),
                          ),
                          const Divider(height: 1, indent: 18, endIndent: 18),
                          _settingRow(
                            icon: Icons.auto_awesome_rounded,
                            title: 'Lộ trình cá nhân hóa',
                            subtitle:
                                'Kết nối Gemini và tạo lại bài học theo mục tiêu.',
                            onTap: _isUpdating ? null : _showAiKeyDialog,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    DuoCard(
                      padding: EdgeInsets.zero,
                      child: _settingRow(
                        icon: Icons.favorite_outline_rounded,
                        title: stats.hearts == stats.maxHearts
                            ? 'Năng lượng đã đầy'
                            : 'Nạp lại năng lượng',
                        subtitle: stats.hearts == stats.maxHearts
                            ? 'Bạn đã sẵn sàng cho bài học tiếp theo.'
                            : 'Hồi đầy ${stats.maxHearts} tim để tiếp tục luyện tập.',
                        color: AppColors.redShadow,
                        tint: AppColors.redLight,
                        trailing: Text(
                          '${stats.hearts}/${stats.maxHearts}',
                          style: const TextStyle(
                            color: AppColors.redShadow,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                        onTap: stats.hearts == stats.maxHearts || _isUpdating
                            ? null
                            : () {
                                ref
                                    .read(userStatsProvider.notifier)
                                    .refillHearts();
                                _notice(
                                  'Đã hồi đầy ${stats.maxHearts} tim. Cùng học tiếp nhé!',
                                );
                              },
                      ),
                    ),
                    const SizedBox(height: 28),
                    _groupTitle(
                      'Tài khoản và lộ trình',
                      'Dữ liệu học được lưu theo tài khoản trên thiết bị.',
                    ),
                    const SizedBox(height: 12),
                    DuoCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _settingRow(
                            icon: Icons.restart_alt_rounded,
                            title: 'Làm lại khảo sát lộ trình',
                            subtitle:
                                'Chọn mục tiêu mới và bắt đầu lại tiến độ.',
                            onTap: _isUpdating ? null : _resetRoadmap,
                          ),
                          const Divider(height: 1, indent: 18, endIndent: 18),
                          _settingRow(
                            icon: Icons.logout_rounded,
                            title: 'Đăng xuất tài khoản',
                            subtitle:
                                'Bạn có thể đăng nhập lại để tiếp tục học.',
                            color: AppColors.redShadow,
                            tint: AppColors.redLight,
                            onTap: _isUpdating ? null : _logout,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Row(
                      children: [
                        Icon(
                          Icons.eco_outlined,
                          color: AppColors.green,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Thêm một từ. Tự tin thêm một chút.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textMedium,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _identity(UserStats stats) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.greenBackground,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: AppColors.greenLight),
    ),
    child: FutureBuilder<Map<String, String>?>(
      future: _user,
      builder: (context, snapshot) {
        final username = snapshot.data?['username'] ?? 'Capy Explorer';
        final phone = snapshot.data?['phone'] ?? '';
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 64,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(20)),
                child: CapyMascotWidget(
                  state: MascotState.celebrating,
                  size: 64,
                  animate: false,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NGƯỜI BẠN CỦA CAPY',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .8,
                      color: AppColors.greenShadow,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    username,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                      color: AppColors.forest,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    phone.isNotEmpty
                        ? phone
                        : '${stats.completedLessonIds.length} bài học đã hoàn thành',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMedium,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _progress(UserStats stats) => DuoCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Những bước tiến của bạn',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.forest,
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 600 ? 4 : 2;
            final width = (constraints.maxWidth - 20 * (columns - 1)) / columns;
            return Wrap(
              spacing: 20,
              runSpacing: 24,
              children: [
                _stat(
                  Icons.local_fire_department_rounded,
                  '${stats.streak}',
                  'Ngày liên tiếp',
                  AppColors.orange,
                  width,
                ),
                _stat(
                  Icons.diamond_outlined,
                  '${stats.gems}',
                  'Kim cương',
                  AppColors.blue,
                  width,
                ),
                _stat(
                  Icons.bolt_rounded,
                  '${stats.totalXp}',
                  'Điểm kinh nghiệm',
                  AppColors.green,
                  width,
                ),
                _stat(
                  Icons.task_alt_rounded,
                  '${stats.completedLessonIds.length}',
                  'Bài hoàn thành',
                  AppColors.purple,
                  width,
                ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _stat(
    IconData icon,
    String value,
    String label,
    Color color,
    double width,
  ) => SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            fontSize: 26,
            height: 1.1,
            fontWeight: FontWeight.w900,
            color: AppColors.forest,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppColors.textMedium,
          ),
        ),
      ],
    ),
  );

  Widget _groupTitle(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: AppColors.forest,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        subtitle,
        style: const TextStyle(
          fontSize: 13,
          height: 1.5,
          color: AppColors.textMedium,
        ),
      ),
    ],
  );

  Widget _settingIcon(IconData icon, Color color, Color tint) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, size: 22, color: color),
  );

  Widget _settingRow({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
    Color color = AppColors.green,
    Color tint = AppColors.greenBackground,
    Widget? trailing,
  }) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    leading: _settingIcon(icon, color, tint),
    title: Text(
      title,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: AppColors.textDark,
      ),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        subtitle,
        style: const TextStyle(
          fontSize: 13,
          height: 1.45,
          color: AppColors.textMedium,
        ),
      ),
    ),
    trailing:
        trailing ??
        Icon(
          Icons.chevron_right_rounded,
          color: onTap == null ? AppColors.textLight : AppColors.textMedium,
          size: 20,
        ),
  );
}
