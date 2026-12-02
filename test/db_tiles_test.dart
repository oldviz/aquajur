import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aquarium_journal/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> createAquarium() => db.createAquarium(
        name: 'Тестовый',
        volume: 100,
        l: 80,
        w: 35,
        h: 45,
        glassThicknessMm: 8,
        airGapCm: 2,
        substrateHeightCm: 5,
        substrateDisplacementFactor: 0.65,
      );

  test('tilesOnce: без записей lastActivity = null', () async {
    await createAquarium();
    final tiles = await db.tilesOnce();
    expect(tiles, hasLength(1));
    expect(tiles.single.lastActivity, isNull);
  });

  test('tilesOnce: lastActivity = MAX(updatedAt) по всем таблицам, deleted игнорируется',
      () async {
    final aid = await createAquarium();

    final tTest = DateTime(2026, 1, 1, 10);
    final tMaint = DateTime(2026, 2, 1, 10);
    final tNote = DateTime(2026, 3, 1, 10);
    final tDeleted = DateTime(2026, 4, 1, 10);
    final tFert = DateTime(2025, 12, 1, 10);

    await db.into(db.testTypes).insert(TestTypesCompanion.insert(
      id: 'tt1',
      name: 'pH: Кислотность',
      isDefault: true,
      updatedAt: tTest,
    ));
    await db.into(db.waterTests).insert(WaterTestsCompanion.insert(
      id: 'wt1',
      aquariumId: aid,
      testTypeId: 'tt1',
      value: '7.0',
      testDate: tTest,
      updatedAt: tTest,
    ));
    await db.into(db.maintenanceRecords).insert(MaintenanceRecordsCompanion.insert(
      id: 'm1',
      aquariumId: aid,
      maintenanceType: 'Подмена воды',
      volumeOrAmount: 20,
      actionDate: tMaint,
      updatedAt: tMaint,
    ));
    await db.into(db.notes).insert(NotesCompanion.insert(
      id: 'n1',
      aquariumId: aid,
      content: 'заметка',
      noteDate: tNote,
      updatedAt: tNote,
    ));
    // Самая свежая, но удалённая — не должна учитываться.
    await db.into(db.hydrobionts).insert(HydrobiontsCompanion.insert(
      id: 'h1',
      aquariumId: aid,
      species: 'Неон',
      quantity: 10,
      action: 'added',
      hydrobiontType: 'Рыбы',
      actionDate: tDeleted,
      updatedAt: tDeleted,
      deleted: const Value(true),
    ));
    await db.into(db.fertilizerTypes).insert(FertilizerTypesCompanion.insert(
      id: 'ft1',
      name: 'Удо',
      isDefault: true,
      updatedAt: tFert,
    ));
    await db.into(db.fertilizerApplications).insert(
      FertilizerApplicationsCompanion.insert(
        id: 'fa1',
        aquariumId: aid,
        fertilizerTypeId: 'ft1',
        dosage: 1,
        totalAmount: 10,
        actionDate: tFert,
        updatedAt: tFert,
      ),
    );

    final tiles = await db.tilesOnce();
    expect(tiles.single.lastActivity, tNote);
    expect(tiles.single.aquarium.id, aid);
    expect(tiles.single.aquarium.name, 'Тестовый');
  });

  test('watchTiles: обновляется при добавлении записи (readsFrom)', () async {
    final aid = await createAquarium();

    final emissions = <DateTime?>[];
    final sub = db.watchTiles().listen((tiles) {
      emissions.add(tiles.single.lastActivity);
    });

    // Ждём первый эмит (пустая активность).
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(emissions, [null]);

    final tNew = DateTime(2026, 5, 1, 12);
    await db.into(db.notes).insert(NotesCompanion.insert(
      id: 'n2',
      aquariumId: aid,
      content: 'новая',
      noteDate: tNew,
      updatedAt: tNew,
    ));

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(emissions, [null, tNew]);

    await sub.cancel();
  });

  test('dedupeTypeNames: переносит записи на канонический тип и гасит дубль',
      () async {
    final aid = await createAquarium();
    final t = DateTime(2026, 1, 1);

    await db.into(db.testTypes).insert(TestTypesCompanion.insert(
      id: 'canon',
      name: 'pH: Кислотность',
      isDefault: true,
      updatedAt: t,
    ));
    await db.into(db.testTypes).insert(TestTypesCompanion.insert(
      id: 'dup',
      name: 'pH: Кислотность',
      isDefault: false,
      updatedAt: t,
    ));
    await db.into(db.waterTests).insert(WaterTestsCompanion.insert(
      id: 'wt2',
      aquariumId: aid,
      testTypeId: 'dup',
      value: '6.5',
      testDate: t,
      updatedAt: t,
    ));

    await db.dedupeTypeNames();

    final test = await (db.select(db.waterTests)
          ..where((x) => x.id.equals('wt2')))
        .getSingle();
    expect(test.testTypeId, 'canon');

    final dup = await (db.select(db.testTypes)
          ..where((x) => x.id.equals('dup')))
        .getSingle();
    expect(dup.deleted, isTrue);

    // Повторный вызов — no-op (условные проверки пропускают UPDATE-ы).
    final before = await db.select(db.testTypes).get();
    await db.dedupeTypeNames();
    final after = await db.select(db.testTypes).get();
    expect(after.map((r) => r.updatedAt), before.map((r) => r.updatedAt));
  });
}