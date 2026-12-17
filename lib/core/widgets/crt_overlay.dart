import 'package:material_ui/material_ui.dart';

class CrtOverlay extends StatelessWidget {
  final bool enabled;
  final double scanlineOpacity;

  const CrtOverlay({
    super.key,
    this.enabled = true,
    this.scanlineOpacity = 0.09,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        painter: _CrtPainter(scanlineOpacity: scanlineOpacity),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CrtPainter extends CustomPainter {
  final double scanlineOpacity;

  _CrtPainter({required this.scanlineOpacity});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = Colors.black.withValues(alpha: scanlineOpacity)
      ..strokeWidth = 1.0;

    for (double y = 0; y < size.height; y += 3.5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    final vignetteRect = Offset.zero & size;
    final vignettePaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.92,
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.28),
        ],
        stops: const [0.65, 1.0],
      ).createShader(vignetteRect);

    canvas.drawRect(vignetteRect, vignettePaint);
  }

  @override
  bool shouldRepaint(covariant _CrtPainter oldDelegate) {
    return oldDelegate.scanlineOpacity != scanlineOpacity;
  }
}
