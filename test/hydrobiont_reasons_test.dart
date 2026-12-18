import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/core/hydrobiont_reasons.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/tabs/forms/hydrobiont_form.dart';
import 'package:aquarium_journal/widgets/wizard_form_sheet.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<String> makeAquarium(AppDatabase db) => db.createAquarium(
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

  test('normalizeReason: валидные коды, дефолты и рассогласования', () {
    expect(normalizeReason('birth', 'added'), 'birth');
    expect(normalizeReason('death', 'removed'), 'death');
    expect(normalizeReason(null, 'added'), 'stock');
    expect(normalizeReason('', 'removed'), 'rehome');
    expect(normalizeReason('unknown', 'added'), 'stock');
    // Причина не того направления заменяется обобщённой.
    expect(normalizeReason('death', 'added'), 'stock');
    expect(normalizeReason('stock', 'removed'), 'rehome');
    expect(reasonsForAction('added').map((r) => r.code), ['stock', 'birth']);
    expect(reasonsForAction('removed').map((r) => r.code), ['rehome', 'death']);
  });

  test('saveHydrobiont: причина по умолчанию и явная', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aqId = await makeAquarium(db);

    await db.saveHydrobiont(
        aqId, null, 'Гуппи', 5, 'added', 'Рыбы', DateTime(2026, 12, 18));
    await db.saveHydrobiont(
        aqId, null, 'Гуппи', 2, 'removed', 'Рыбы', DateTime(2026, 12, 18),
        reason: 'death');

    final rows = await db.select(db.hydrobionts).get();
    expect(rows[0].reason, 'stock');
    expect(rows[1].reason, 'death');
  });

  test('миграция 17→18: старым записям присваивается обобщённая причина',
      () async {
    final dir = Directory.systemTemp.createTempSync('aq_migration');
    final file = File('${dir.path}/db.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));

    final db1 = AppDatabase(NativeDatabase(file));
    final aqId = await makeAquarium(db1);
    await db1.saveHydrobiont(
        aqId, null, 'Гуппи', 5, 'added', 'Рыбы', DateTime(2026, 12, 1));
    await db1.saveHydrobiont(
        aqId, null, 'Гуппи', 2, 'removed', 'Рыбы', DateTime(2026, 12, 2));
    // Имитируем старую схему: колонки reason нет, таблицы запасов нет,
    // версия 17.
    await db1.customStatement('ALTER TABLE hydrobionts DROP COLUMN reason');
    await db1.customStatement('DROP TABLE supplies');
    await db1.customStatement('PRAGMA user_version = 17');
    await db1.close();

    final db2 = AppDatabase(NativeDatabase(file));
    addTearDown(db2.close);
    final rows = await (db2.select(db2.hydrobionts)
          ..orderBy([(t) => OrderingTerm.asc(t.actionDate)]))
        .get();
    expect(rows[0].reason, 'stock');
    expect(rows[1].reason, 'rehome');
  });

  test('синхронизация: бандл без причины и с причиной', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aqId = await makeAquarium(db);

    // Ключи — как в реальном экспорте (SELECT *): snake_case.
    Map<String, dynamic> row(String id, String action, {String? reason}) => {
          'id': id,
          'aquarium_id': aqId,
          'species': 'Гуппи',
          'quantity': 3,
          'action': action,
          if (reason != null) 'reason': reason,
          'hydrobiont_type': 'Рыбы',
          'action_date': DateTime(2026, 12, 18).toIso8601String(),
          'updated_at': DateTime(2026, 12, 18, 12).toIso8601String(),
          'deleted': false,
        };

    await db.mergeBundle({
      'hydrobionts': [
        row('h1', 'added'), // старый бандл без причины
        row('h2', 'added', reason: 'birth'),
        row('h3', 'removed', reason: 'death'),
      ],
    });

    final rows = await (db.select(db.hydrobionts)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    expect(rows.map((r) => r.reason), ['stock', 'birth', 'death']);
  });

  testWidgets('форма обитателя: переключатель причин и сохранение',
      (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aqId = await makeAquarium(db);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<void>(
              context,
              (_, wizard) => HydrobiontForm(
                db: db,
                aquariumId: aqId,
                presetType: 'Рыбы',
                wizard: wizard,
              ),
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    // Причина по умолчанию — Доселение; варианты только прихода.
    expect(find.text('Доселение'), findsOneWidget);
    expect(find.text('Рождение'), findsOneWidget);
    expect(find.text('Отселение'), findsNothing);

    // Смена направления сбрасывает причину на дефолт ухода.
    await tester.tap(find.text('Убрано'));
    await tester.pumpAndSettle();
    expect(find.text('Отселение'), findsOneWidget);
    expect(find.text('Гибель'), findsOneWidget);
    expect(find.text('Доселение'), findsNothing);

    // Выбираем Гибель, заполняем название и сохраняем.
    await tester.tap(find.text('Гибель'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Гуппи');
    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pumpAndSettle();

    final rows = await db.select(db.hydrobionts).get();
    expect(rows.single.action, 'removed');
    expect(rows.single.reason, 'death');
    expect(rows.single.quantity, 1);

    // drift watch-потоки при отмене ставят zero-timer.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  });
}
