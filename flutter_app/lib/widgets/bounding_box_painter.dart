import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../models/detection_model.dart';

class BoundingBoxPainter extends CustomPainter {
  final List<DetectionBox> detections;
  final int imageWidth;
  final int imageHeight;
  final bool scaleForResolution;

  const BoundingBoxPainter({
    required this.detections,
    required this.imageWidth,
    required this.imageHeight,
    this.scaleForResolution = false,
  });

  Color _colorForLabel(String label) {
    switch (label) {
      case 'with_helmet':
        return AppColors.compliant;
      case 'without_helmet':
        return AppColors.violation;
      case 'number_plate':
        return AppColors.primaryBlue;
      case 'rider':
        return AppColors.warning;
      case 'spion':
        return AppColors.accentViolet;
      default:
        return Colors.blueGrey;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (imageWidth <= 0 || imageHeight <= 0) return;

    final scaleX = size.width / imageWidth;
    final scaleY = size.height / imageHeight;
    final uiScale =
        scaleForResolution ? (size.width / 420.0).clamp(1.0, 2.8) : 1.0;
    final counters = <String, int>{};

    for (final det in detections) {
      final color = _colorForLabel(det.label);
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * uiScale;

      final rect = Rect.fromLTRB(
        (det.bbox.x1 * scaleX).clamp(0.0, size.width),
        (det.bbox.y1 * scaleY).clamp(0.0, size.height),
        (det.bbox.x2 * scaleX).clamp(0.0, size.width),
        (det.bbox.y2 * scaleY).clamp(0.0, size.height),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(6 * uiScale)),
        paint,
      );

      final nextCount = (counters[det.label] ?? 0) + 1;
      counters[det.label] = nextCount;
      // Label bersih tanpa angka persen (%) — sinkron dengan anotator Bot Telegram
      final text = det.label == 'rider'
          ? 'Pengendara #$nextCount'
          : (det.label == 'spion' ? 'Spion #$nextCount' : det.displayLabel);

      final textPainter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.white,
            fontSize: 11 * uiScale,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);

      final padH = 6.0 * uiScale;
      final padV = 2.5 * uiScale;
      final labelTop =
          (rect.top - textPainter.height - (6 * uiScale)).clamp(0.0, size.height);
      final maxLeft =
          (size.width - textPainter.width - (padH * 2)).clamp(0.0, size.width);
      final labelRect = Rect.fromLTWH(
        rect.left.clamp(0.0, maxLeft),
        labelTop,
        textPainter.width + (padH * 2),
        textPainter.height + (padV * 2),
      );

      canvas.drawRRect(
        RRect.fromRectAndRadius(labelRect, Radius.circular(6 * uiScale)),
        Paint()..color = color,
      );
      textPainter.paint(canvas, Offset(labelRect.left + padH, labelRect.top + padV));
    }
  }

  @override
  bool shouldRepaint(covariant BoundingBoxPainter oldDelegate) {
    return oldDelegate.detections != detections ||
        oldDelegate.imageWidth != imageWidth ||
        oldDelegate.imageHeight != imageHeight ||
        oldDelegate.scaleForResolution != scaleForResolution;
  }
}
