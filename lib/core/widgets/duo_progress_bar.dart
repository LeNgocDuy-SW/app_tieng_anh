import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class DuoProgressBar extends StatelessWidget {
  final double progress; // 0.0 to 1.0
  final Color progressColor;
  final Color backgroundColor;
  final double height;
  final double borderRadius;

  const DuoProgressBar({
    super.key,
    required this.progress,
    this.progressColor = AppColors.green,
    this.backgroundColor = AppColors.lockedGray,
    this.height = 14.0,
    this.borderRadius = 10.0,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Tiến độ',
    value: '${(progress.clamp(0, 1) * 100).round()}%',
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: LinearProgressIndicator(
          value: value,
          minHeight: height,
          color: progressColor,
          backgroundColor: backgroundColor,
        ),
      ),
    ),
  );
}
