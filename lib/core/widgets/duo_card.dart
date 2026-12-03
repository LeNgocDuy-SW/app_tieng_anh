import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class DuoCard extends StatefulWidget {
  final Widget child;
  final Color backgroundColor;
  final Color borderColor;
  final Color shadowColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final double? width;
  final double? height;

  const DuoCard({
    super.key,
    required this.child,
    this.backgroundColor = Colors.white,
    this.borderColor = AppColors.cardBorder,
    this.shadowColor = AppColors.cardShadow,
    this.borderRadius = 20.0,
    this.padding = const EdgeInsets.all(16.0),
    this.margin = EdgeInsets.zero,
    this.onTap,
    this.width,
    this.height,
  });

  @override
  State<DuoCard> createState() => _DuoCardState();
}

class _DuoCardState extends State<DuoCard> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Padding(
      padding: widget.margin,
      child: MouseRegion(
        onEnter: widget.onTap == null
            ? null
            : (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: widget.onTap == null ? [] : [
              BoxShadow(
                color: AppColors.forest.withValues(
                  alpha: _hovered ? .07 : .025,
                ),
                blurRadius: _hovered ? 20 : 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: widget.backgroundColor,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              side: BorderSide(
                color: _hovered
                    ? AppColors.green.withValues(alpha: .4)
                    : widget.borderColor,
              ),
            ),
            child: InkWell(
              onTap: widget.onTap,
              hoverColor: AppColors.green.withValues(alpha: .025),
              child: Padding(padding: widget.padding, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}
