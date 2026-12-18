import 'package:material_ui/material_ui.dart';

/// Гибель: скелет рыбки.
class DeathPainter extends CustomPainter {
  final Color color;

  DeathPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.06
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Хребет.
    canvas.drawLine(
      Offset(w * 0.16, h * 0.50),
      Offset(w * 0.76, h * 0.50),
      stroke,
    );

    // Хвостовые лучи.
    canvas.drawLine(
      Offset(w * 0.16, h * 0.50),
      Offset(w * 0.06, h * 0.32),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.16, h * 0.50),
      Offset(w * 0.06, h * 0.68),
      stroke,
    );

    // Рёбра: три пары, изогнуты к хвосту.
    for (final x in [0.32, 0.46, 0.60]) {
      final ribDown = Path()
        ..moveTo(w * x, h * 0.50)
        ..quadraticBezierTo(w * (x - 0.01), h * 0.64, w * (x - 0.08), h * 0.74);
      final ribUp = Path()
        ..moveTo(w * x, h * 0.50)
        ..quadraticBezierTo(w * (x - 0.01), h * 0.36, w * (x - 0.08), h * 0.26);
      canvas.drawPath(ribDown, stroke);
      canvas.drawPath(ribUp, stroke);
    }

    canvas.saveLayer(null, Paint());

    // Череп с глазницей.
    canvas.drawCircle(Offset(w * 0.82, h * 0.50), w * 0.12, fill);
    final eyeCut = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(w * 0.85, h * 0.46), w * 0.04, eyeCut);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant DeathPainter oldDelegate) =>
      oldDelegate.color != color;
}
