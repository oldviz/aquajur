import 'package:material_ui/material_ui.dart';

/// Отселение: рыбка в аквариуме, стрелка выходит наверх.
class RehomePainter extends CustomPainter {
  final Color color;

  RehomePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.07
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Стенки аквариума (открытый сверху).
    final tank = Path()
      ..moveTo(w * 0.12, h * 0.44)
      ..lineTo(w * 0.12, h * 0.88)
      ..lineTo(w * 0.88, h * 0.88)
      ..lineTo(w * 0.88, h * 0.44);
    canvas.drawPath(tank, stroke);

    // Стрелка вверх, выходит из аквариума.
    canvas.drawLine(
      Offset(w * 0.50, h * 0.52),
      Offset(w * 0.50, h * 0.24),
      stroke,
    );
    final arrowHead = Path()
      ..moveTo(w * 0.36, h * 0.26)
      ..lineTo(w * 0.64, h * 0.26)
      ..lineTo(w * 0.50, h * 0.08)
      ..close();
    canvas.drawPath(arrowHead, fill);

    canvas.saveLayer(null, Paint());

    // Рыбка внутри аквариума.
    final body = Path()
      ..moveTo(w * 0.34, h * 0.70)
      ..cubicTo(w * 0.42, h * 0.59, w * 0.62, h * 0.59, w * 0.70, h * 0.70)
      ..cubicTo(w * 0.62, h * 0.81, w * 0.42, h * 0.81, w * 0.34, h * 0.70)
      ..close();
    final tail = Path()
      ..moveTo(w * 0.34, h * 0.70)
      ..lineTo(w * 0.24, h * 0.62)
      ..lineTo(w * 0.28, h * 0.70)
      ..lineTo(w * 0.24, h * 0.78)
      ..close();
    canvas.drawPath(body, fill);
    canvas.drawPath(tail, fill);

    final eyeCut = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(w * 0.62, h * 0.67), w * 0.035, eyeCut);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RehomePainter oldDelegate) =>
      oldDelegate.color != color;
}
