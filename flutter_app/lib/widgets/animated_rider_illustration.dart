import 'package:material_ui/material_ui.dart';

/// Ilustrasi pengendara polisi berbasis Animated WebP transparan
/// `assets/animations/motocheck_rider.webp`. Parameter `onDarkGradient` dan
/// `idleCycles` dipertahankan demi kompatibilitas dengan pemanggil.
class AnimatedRiderIllustration extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!animate || disableAnimations) {
      return RepaintBoundary(
        child: SizedBox(
          width: width,
          height: height,
          child: const SizedBox.shrink(),
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: Image.asset(
          'assets/animations/motocheck_rider.webp',
          width: width,
          height: height,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Ilustrasi pengendara polisi MotoCheck',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
