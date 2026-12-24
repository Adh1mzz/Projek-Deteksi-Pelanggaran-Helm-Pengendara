import 'package:material_ui/material_ui.dart';

/// Wordmark MotoCheck dengan tanda centang hijau pada huruf `k` selaras logo.
class MotoCheckWordmark extends StatelessWidget {
  final double fontSize;
  final Color textColor;
  final Color accentColor;
  final String? subtitle;
  final Color? subtitleColor;
  final TextAlign textAlign;

  const MotoCheckWordmark({
    super.key,
    this.fontSize = 32,
    this.textColor = Colors.white,
    this.accentColor = const Color(0xFF10B981),
    this.subtitle,
    this.subtitleColor,
    this.textAlign = TextAlign.center,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -fontSize * 0.025,
      color: textColor,
      height: 1.0,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: textAlign == TextAlign.left
          ? CrossAxisAlignment.start
          : textAlign == TextAlign.right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.center,
      children: [
        Semantics(
          label: 'MotoCheck',
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('MotoChec', style: baseStyle),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Text('k', style: baseStyle),
                    Positioned(
                      left: fontSize * 0.04,
                      top: fontSize * 0.24,
                      child: CustomPaint(
                        size: Size(fontSize * 0.52, fontSize * 0.42),
                        painter: _CheckAccentPainter(color: accentColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          SizedBox(height: fontSize * 0.22),
          Text(
            subtitle!,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: (fontSize * 0.28).clamp(10.0, 14.0),
              fontWeight: FontWeight.w600,
              letterSpacing: fontSize * 0.045,
              color: subtitleColor ?? textColor.withValues(alpha: 0.78),
              height: 1.2,
            ),
          ),
        ],
      ],
    );
  }
}

class _CheckAccentPainter extends CustomPainter {
  final Color color;

  const _CheckAccentPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.height * 0.26
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.54)
      ..lineTo(size.width * 0.38, size.height * 0.86)
      ..lineTo(size.width * 0.96, size.height * 0.14);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckAccentPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Bingkai sudut viewfinder ganda (putih luar + hijau dalam) sesuai logo MotoCheck.
class ViewfinderBrackets extends StatelessWidget {
  final double width;
  final double height;
  final double glowOpacity;
  final Color outerColor;
  final Color innerColor;

  const ViewfinderBrackets({
    super.key,
    required this.width,
    required this.height,
    this.glowOpacity = 0.0,
    this.outerColor = const Color(0xFFE2E8F0),
    this.innerColor = const Color(0xFF10B981),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, height),
      painter: _ViewfinderBracketsPainter(
        glowOpacity: glowOpacity,
        outerColor: outerColor,
        innerColor: innerColor,
      ),
    );
  }
}

class _ViewfinderBracketsPainter extends CustomPainter {
  final double glowOpacity;
  final Color outerColor;
  final Color innerColor;

  const _ViewfinderBracketsPainter({
    required this.glowOpacity,
    required this.outerColor,
    required this.innerColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (glowOpacity > 0.01) {
      final center = Offset(size.width / 2, size.height / 2);
      final radius = size.width * 0.52;
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            innerColor.withValues(alpha: 0.28 * glowOpacity),
            innerColor.withValues(alpha: 0.08 * glowOpacity),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, glowPaint);
    }

    final outerStroke = (size.width * 0.018).clamp(2.2, 4.0);
    final innerStroke = (size.width * 0.014).clamp(1.8, 3.2);
    final arm = size.width * 0.22;
    final rOuter = size.width * 0.11;
    final gap = outerStroke * 2.7;
    final rInner = (rOuter - gap).clamp(6.0, rOuter);

    _drawCornerSet(
      canvas,
      size,
      inset: 0,
      arm: arm,
      radius: rOuter,
      paint: Paint()
        ..color = outerColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = outerStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    _drawCornerSet(
      canvas,
      size,
      inset: gap,
      arm: (arm - gap * 0.65).clamp(12.0, arm),
      radius: rInner,
      paint: Paint()
        ..color = innerColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = innerStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawCornerSet(
    Canvas canvas,
    Size size, {
    required double inset,
    required double arm,
    required double radius,
    required Paint paint,
  }) {
    final l = inset;
    final t = inset;
    final r = size.width - inset;
    final b = size.height - inset;

    final path = Path()
      // Kiri atas
      ..moveTo(l, t + arm)
      ..lineTo(l, t + radius)
      ..quadraticBezierTo(l, t, l + radius, t)
      ..lineTo(l + arm, t)
      // Kanan atas
      ..moveTo(r - arm, t)
      ..lineTo(r - radius, t)
      ..quadraticBezierTo(r, t, r, t + radius)
      ..lineTo(r, t + arm)
      // Kiri bawah
      ..moveTo(l, b - arm)
      ..lineTo(l, b - radius)
      ..quadraticBezierTo(l, b, l + radius, b)
      ..lineTo(l + arm, b)
      // Kanan bawah
      ..moveTo(r - arm, b)
      ..lineTo(r - radius, b)
      ..quadraticBezierTo(r, b, r, b - radius)
      ..lineTo(r, b - arm);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ViewfinderBracketsPainter oldDelegate) =>
      oldDelegate.glowOpacity != glowOpacity ||
      oldDelegate.outerColor != outerColor ||
      oldDelegate.innerColor != innerColor;
}
