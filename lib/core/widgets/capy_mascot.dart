import 'package:flutter/material.dart';

enum MascotState { idle, listening, celebrating, encouraging }

/// Original CapyLingo artwork, isolated from its app-icon background.
class CapyMascotWidget extends StatefulWidget {
  final MascotState state;
  final double size;
  final bool animate;
  const CapyMascotWidget({
    super.key,
    this.state = MascotState.idle,
    this.size = 100,
    this.animate = true,
  });
  @override
  State<CapyMascotWidget> createState() => _CapyMascotWidgetState();
}

class _CapyMascotWidgetState extends State<CapyMascotWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant CapyMascotWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _sync();
  }

  void _sync() {
    if (widget.animate &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled) {
      _controller.repeat(reverse: true, count: 2);
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _controller,
      child: Image.asset(
        'assets/images/capy_cutout.png',
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
      builder: (context, child) => Transform.translate(
        offset: Offset(
          0,
          -5 * Curves.easeInOutSine.transform(_controller.value),
        ),
        child: child,
      ),
    ),
  );
}
