import 'package:material_ui/material_ui.dart';

/// Рождение: икринка с мальком внутри.
class BirthPainter extends CustomPainter {
  final Color color;

  BirthPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.saveLayer(null, Paint());

    // Икринка: заполненный овал с вырезанной серединой (кольцо).
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.52),
        width: w * 0.72,
        height: h * 0.84,
      ),
      fill,
    );
    final innerCut = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.52),
        width: w * 0.56,
        height: h * 0.68,
      ),
      innerCut,
    );

    // Малёк внутри икринки.
    final body = Path()
      ..moveTo(w * 0.38, h * 0.54)
      ..cubicTo(w * 0.44, h * 0.45, w * 0.58, h * 0.45, w * 0.64, h * 0.54)
      ..cubicTo(w * 0.58, h * 0.63, w * 0.44, h * 0.63, w * 0.38, h * 0.54)
      ..close();
    final tail = Path()
      ..moveTo(w * 0.38, h * 0.54)
      ..lineTo(w * 0.30, h * 0.47)
      ..lineTo(w * 0.33, h * 0.54)
      ..lineTo(w * 0.30, h * 0.61)
      ..close();
    canvas.drawPath(body, fill);
    canvas.drawPath(tail, fill);

    canvas.drawCircle(Offset(w * 0.58, h * 0.51), w * 0.028, innerCut);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BirthPainter oldDelegate) =>
      oldDelegate.color != color;
}
