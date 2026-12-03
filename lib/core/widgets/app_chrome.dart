import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_colors.dart';
import 'capy_mascot.dart';

class AppMotion {
  static final enabled = ValueNotifier<bool>(true);
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool('ui_motion_enabled') ?? true;
    } catch (_) {}
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ui_motion_enabled', value);
  }
}

/// A short, one-shot entrance. Content remains visible with reduced motion.
class AppEntrance extends StatelessWidget {
  final Widget child;
  final Duration duration;
  const AppEntrance({super.key, required this.child, this.duration = const Duration(milliseconds: 420)});
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

class BrandMark extends StatelessWidget {
  final bool light;
  final double size;
  const BrandMark({super.key, this.light = false, this.size = 25});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: light ? AppColors.lime : AppColors.green,
          borderRadius: BorderRadius.circular(12),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: const CapyMascotWidget(size: 36, animate: false),
        ),
      ),
      const SizedBox(width: 10),
      Text(
        'capylingo',
        style: TextStyle(
          fontFamily: 'CapySans',
          fontSize: size,
          fontWeight: FontWeight.w900,
          letterSpacing: -1,
          color: light ? Colors.white : AppColors.forest,
        ),
      ),
    ],
  );
}

class SectionHeading extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final IconData icon;
  const SectionHeading({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: AppColors.green,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 27,
                  height: 1.15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.9,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  fontFamily: 'CapySans',
                  fontSize: 14,
                  height: 1.5,
                  color: AppColors.textMedium,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AppColors.cardBorder),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(icon, color: AppColors.green),
        ),
      ],
    ),
  );
}

/// Gives forms and lessons a readable measure on wide windows.
class FocusFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const FocusFrame({super.key, required this.child, this.maxWidth = 600});
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox.expand(child: child),
      ),
    ),
  );
}
