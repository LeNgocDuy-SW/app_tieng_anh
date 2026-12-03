import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';

enum DuoButtonVariant {
  primaryGreen,
  secondaryWhite,
  blue,
  orange,
  red,
  purple,
  yellow,
  ghost,
}

class DuoButton extends StatefulWidget {
  final String? text;
  final Widget? child;
  final IconData? icon;
  final VoidCallback? onPressed;
  final DuoButtonVariant variant;
  final Color? color;
  final Color? borderColor;
  final Color? bottomLipColor;
  final Color? textColor;
  final double? width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final bool isLoading;

  const DuoButton({
    super.key,
    this.text,
    this.child,
    this.icon,
    required this.onPressed,
    this.variant = DuoButtonVariant.primaryGreen,
    this.color,
    this.borderColor,
    this.bottomLipColor,
    this.textColor,
    this.width,
    this.height = 50.0,
    this.borderRadius = 16.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 20.0),
    this.fontSize = 16.0,
    this.isLoading = false,
  });

  @override
  State<DuoButton> createState() => _DuoButtonState();
}

class _DuoButtonState extends State<DuoButton> {
  bool _isPressed = false;
  bool _hovered = false;

  (Color, Color, Color, Color) _resolveColors() {
    if (widget.color != null && widget.bottomLipColor != null) {
      return (
        widget.color!,
        widget.borderColor ?? widget.bottomLipColor!,
        widget.bottomLipColor!,
        widget.textColor ?? Colors.white,
      );
    }

    switch (widget.variant) {
      case DuoButtonVariant.primaryGreen:
        return (
          AppColors.green,
          AppColors.greenShadow,
          AppColors.greenShadow,
          Colors.white,
        );
      case DuoButtonVariant.blue:
        return (
          AppColors.blue,
          AppColors.blueShadow,
          AppColors.blueShadow,
          Colors.white,
        );
      case DuoButtonVariant.orange:
        return (
          AppColors.orange,
          AppColors.orangeShadow,
          AppColors.orangeShadow,
          Colors.white,
        );
      case DuoButtonVariant.red:
        return (
          AppColors.red,
          AppColors.redShadow,
          AppColors.redShadow,
          Colors.white,
        );
      case DuoButtonVariant.purple:
        return (
          AppColors.purple,
          AppColors.purpleShadow,
          AppColors.purpleShadow,
          Colors.white,
        );
      case DuoButtonVariant.yellow:
        return (
          AppColors.yellow,
          AppColors.yellowShadow,
          AppColors.yellowShadow,
          AppColors.textDark,
        );
      case DuoButtonVariant.secondaryWhite:
        return (
          Colors.white,
          widget.borderColor ?? AppColors.cardBorder,
          widget.bottomLipColor ?? AppColors.cardShadow,
          widget.textColor ?? AppColors.textDark,
        );
      case DuoButtonVariant.ghost:
        return (
          Colors.transparent,
          AppColors.cardBorder,
          Colors.transparent,
          AppColors.textMedium,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (resolvedBg, resolvedBorder, _, resolvedText) =
        _resolveColors();
    final bg = widget.color ?? resolvedBg;
    final border = widget.borderColor ?? resolvedBorder;
    final txt = widget.textColor ?? resolvedText;
    final enabled = widget.onPressed != null && !widget.isLoading;
    final outlined =
        widget.variant == DuoButtonVariant.secondaryWhite ||
        widget.variant == DuoButtonVariant.ghost;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    return Semantics(
      button: true,
      enabled: enabled,
      child: AnimatedScale(
        scale: _isPressed && enabled ? 0.98 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: duration,
          width: widget.width,
          constraints: BoxConstraints(minHeight: widget.height < 48 ? 48 : widget.height),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: enabled && !outlined
                ? [
                    BoxShadow(
                      color: bg.withValues(alpha: _isPressed ? 0.03 : 0.08),
                      blurRadius: _hovered ? 14 : 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : [],
          ),
          child: Material(
            color: enabled ? bg : AppColors.lockedGray,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              side: BorderSide(
                color: outlined ? border : Colors.transparent,
                width: 1.2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: enabled
                  ? () {
                      HapticFeedback.lightImpact();
                      widget.onPressed!();
                    }
                  : null,
              onHover: (value) => setState(() => _hovered = value),
              onHighlightChanged: (value) => setState(() => _isPressed = value),
              hoverColor: outlined
                  ? AppColors.green.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.10),
              child: Padding(
                padding: widget.padding,
                child: Center(
                  heightFactor: 1,
                  child: widget.isLoading
                      ? SizedBox(
                          width: 21,
                          height: 21,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: txt,
                          ),
                        )
                      : widget.child ??
                            Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (widget.icon != null) ...[
                                    Icon(
                                      widget.icon,
                                      color: enabled
                                          ? txt
                                          : AppColors.textLight,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 9),
                                  ],
                                  if (widget.text != null)
                                    Flexible(child: Text(
                                      widget.text!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'CapySans',
                                        fontSize: widget.fontSize,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.1,
                                        color: enabled
                                            ? txt
                                            : AppColors.textLight,
                                      ),
                                    )),
                                ],
                            ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
