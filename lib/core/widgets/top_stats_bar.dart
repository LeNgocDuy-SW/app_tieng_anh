import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class TopStatsBar extends StatelessWidget {
  final int streak, gems, hearts, maxHearts;
  final String currentLang;
  final VoidCallback? onStreakTap, onGemsTap, onHeartsTap;
  const TopStatsBar({
    super.key,
    this.streak = 14,
    this.gems = 450,
    this.hearts = 5,
    this.maxHearts = 5,
    this.currentLang = 'EN',
    this.onStreakTap,
    this.onGemsTap,
    this.onHeartsTap,
  });

  Widget _stat(
    IconData icon,
    String text,
    Color color,
    String label,
    VoidCallback? onTap,
  ) => Flexible(
    child: Tooltip(
      message: label,
      child: Semantics(
        label: '$label: $text',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: color, size: 21),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: AppColors.textDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.language_rounded,
                  size: 19,
                  color: AppColors.green,
                ),
                const SizedBox(width: 6),
                Text(
                  currentLang,
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          _stat(
            Icons.local_fire_department_rounded,
            '$streak',
            AppColors.orange,
            'Chuỗi ngày học',
            onStreakTap,
          ),
          _stat(
            Icons.diamond_outlined,
            '$gems',
            AppColors.blue,
            'Kim cương',
            onGemsTap,
          ),
          _stat(
            Icons.favorite_rounded,
            '$hearts/$maxHearts',
            AppColors.red,
            'Năng lượng',
            onHeartsTap,
          ),
        ],
      ),
    ),
  );
}
