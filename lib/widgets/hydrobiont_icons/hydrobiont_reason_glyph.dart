import 'package:material_ui/material_ui.dart';

import 'birth_painter.dart';
import 'death_painter.dart';
import 'rehome_painter.dart';
import 'stock_painter.dart';

/// Монохромная векторная пиктограмма причины движения обитателей
/// (коды — в core/hydrobiont_reasons.dart).
class HydrobiontReasonGlyph extends StatelessWidget {
  final String reason;
  final Color color;
  final double size;

  const HydrobiontReasonGlyph({
    super.key,
    required this.reason,
    required this.color,
    this.size = 22,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        size: Size(size, size),
        painter: _painterFor(reason, color),
      ),
    );
  }
}

CustomPainter _painterFor(String reason, Color color) {
  switch (reason) {
    case 'birth':
      return BirthPainter(color);
    case 'rehome':
      return RehomePainter(color);
    case 'death':
      return DeathPainter(color);
    default:
      return StockPainter(color);
  }
}
