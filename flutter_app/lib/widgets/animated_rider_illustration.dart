import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

/// Ilustrasi pengendara menggunakan animasi Lottie `assets/icons/cop-motorcycle2.json`.
/// Mendukung `idleCycles` (`null` = loop terus di Splash, angka = berhenti setelah
/// sejumlah siklus di Login agar `pumpAndSettle()` pada tes tidak timeout) serta
/// menghormati `MediaQuery.disableAnimations`.
class AnimatedRiderIllustration extends StatefulWidget {
  final double width;
  final double height;
  final bool onDarkGradient;
  final int? idleCycles;
  final bool animate;

  const AnimatedRiderIllustration({
    super.key,
    this.width = 248,
    this.height = 176,
    this.onDarkGradient = false,
    this.idleCycles,
    this.animate = true,
  });

  @override
  State<AnimatedRiderIllustration> createState() =>
      _AnimatedRiderIllustrationState();
}

class _AnimatedRiderIllustrationState extends State<AnimatedRiderIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _completedCycles = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    )..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    final maxCycles = widget.idleCycles;
    if (maxCycles == null || !mounted || !widget.animate) return;
    if (status == AnimationStatus.completed) {
      _completedCycles++;
      if (_completedCycles < maxCycles) {
        _controller.forward(from: 0);
      }
    }
  }

  void _syncPlayback() {
    if (!_loaded || !mounted) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!widget.animate || disableAnimations) {
      _controller.stop();
      return;
    }
    if (widget.idleCycles == null) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_completedCycles < widget.idleCycles! &&
        !_controller.isAnimating) {
      _controller.forward(from: _controller.value == 1 ? 0 : _controller.value);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant AnimatedRiderIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.idleCycles != widget.idleCycles) {
      _completedCycles = 0;
    }
    _syncPlayback();
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedOpacity(
          opacity: _loaded ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: Lottie.asset(
            'assets/icons/cop-motorcycle2.json',
            controller: _controller,
            width: widget.width,
            height: widget.height,
            fit: BoxFit.contain,
            onLoaded: (composition) {
              if (!mounted) return;
              _controller.duration = composition.duration;
              setState(() => _loaded = true);
              _syncPlayback();
            },
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
