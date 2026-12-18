import 'package:material_ui/material_ui.dart';

/// Доселение: рыбка в аквариуме, стрелка входит сверху.
class StockPainter extends CustomPainter {
  final Color color;

  StockPainter(this.color);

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

    // Стрелка вниз, входит в аквариум.
    canvas.drawLine(
      Offset(w * 0.50, h * 0.06),
      Offset(w * 0.50, h * 0.30),
      stroke,
    );
    final arrowHead = Path()
      ..moveTo(w * 0.36, h * 0.28)
      ..lineTo(w * 0.64, h * 0.28)
      ..lineTo(w * 0.50, h * 0.44)
      ..close();
    canvas.drawPath(arrowHead, fill);

    canvas.saveLayer(null, Paint());

    // Рыбка внутри аквариума.
    final body = Path()
      ..moveTo(w * 0.34, h * 0.68)
      ..cubicTo(w * 0.42, h * 0.57, w * 0.62, h * 0.57, w * 0.70, h * 0.68)
      ..cubicTo(w * 0.62, h * 0.79, w * 0.42, h * 0.79, w * 0.34, h * 0.68)
      ..close();
    final tail = Path()
      ..moveTo(w * 0.34, h * 0.68)
      ..lineTo(w * 0.24, h * 0.60)
      ..lineTo(w * 0.28, h * 0.68)
      ..lineTo(w * 0.24, h * 0.76)
      ..close();
    canvas.drawPath(body, fill);
    canvas.drawPath(tail, fill);

    final eyeCut = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(w * 0.62, h * 0.65), w * 0.035, eyeCut);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant StockPainter oldDelegate) =>
      oldDelegate.color != color;
}
