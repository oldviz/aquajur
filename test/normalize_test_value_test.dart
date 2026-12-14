import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aquarium_journal/core/util.dart';
import 'package:aquarium_journal/database/app_database.dart';

void main() {
  test('нулевые значения приводятся к «0», остальные не меняются', () {
    expect(normalizeTestValue('0'), '0');
    expect(normalizeTestValue('0.0'), '0');
    expect(normalizeTestValue('.0'), '0');
    expect(normalizeTestValue('0.00'), '0');
    expect(normalizeTestValue('0,0'), '0');
    expect(normalizeTestValue('-0.0'), '0');
    expect(normalizeTestValue(' 0.0 '), '0');
    expect(normalizeTestValue('0.5'), '0.5');
    expect(normalizeTestValue('7.0'), '7.0');
    expect(normalizeTestValue('не число'), 'не число');
  });

  test('saveTest пишет ноль как «0»', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final aqId = await db.createAquarium(
      name: 'Тест',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 6,
      airGapCm: 2,
      substrateHeightCm: 3,
      substrateDisplacementFactor: 0.5,
    );
    final typeId = await db.addTestType('NO2: Нитриты');

    await db.saveTest(aqId, null, typeId, '0.00', DateTime(2026, 12, 14));

    final rows = await db.select(db.waterTests).get();
    expect(rows.single.value, '0');
  });
}
