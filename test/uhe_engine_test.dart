import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aquarium_journal/services/uhe_engine.dart';

void main() {
  group('UheEngine.getResult (кешированные таблицы)', () {
    test('якорные значения совпадают с исходными таблицами', () {
      expect(UheEngine.getResult('NO3', 0).value, 1.0);
      expect(UheEngine.getResult('NO3', 100).value, 150.0);
      expect(UheEngine.getResult('NO2', 100).value, 1.5);
      expect(UheEngine.getResult('K', 50).value, 5.0);
      expect(UheEngine.getResult('K', 100).value, 25.0);
      expect(UheEngine.getResult('PH5', 0).value, 5.0);
      expect(UheEngine.getResult('PH5', 100).value, 9.0);
    });

    test('повторные вызовы стабильны на всей шкале', () {
      for (var pos = 0; pos <= 100; pos++) {
        final a = UheEngine.getResult('NO3', pos);
        final b = UheEngine.getResult('NO3', pos);
        expect(a.value, b.value);
        expect(a.color, b.color);
      }
    });

    test('IPS и AMOLED кешируются раздельно', () {
      final ips = UheEngine.getResult('NO3', 50);
      final amoled = UheEngine.getResult('NO3', 50, amoled: true);
      expect(ips.color, isNot(amoled.color));

      // Чередование вариантов не портит закешированные значения.
      expect(UheEngine.getResult('NO3', 50).color, ips.color);
      expect(
        UheEngine.getResult('NO3', 50, amoled: true).color,
        amoled.color,
      );
    });

    test('разные тесты не смешиваются в кеше', () {
      final no3 = UheEngine.getResult('NO3', 50);
      final po4 = UheEngine.getResult('PO4', 50);
      expect(no3.color, isNot(po4.color));
      expect(UheEngine.getResult('NO3', 50).value, no3.value);
      expect(UheEngine.getResult('PO4', 50).value, po4.value);
    });

    test('мутность калия: прозрачность креста из геометрической таблицы', () {
      expect(UheEngine.getResult('K', 0).opacity, 1.0);
      expect(UheEngine.getResult('K', 100).opacity, moreOrLessEquals(0.05));
      expect(UheEngine.getResult('K', 0).color, Colors.white);
    });
  });
}