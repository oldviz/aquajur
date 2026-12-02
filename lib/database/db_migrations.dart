// lib/database/db_migrations.dart
part of 'app_database.dart';

extension DbMigrations on AppDatabase {
  /// Начальное наполнение справочников при создании новой БД.
  Future<void> seedDefaults() async {
    final now = DateTime.now();
    for (final type in Catalog.defaultTestTypes) {
      await into(testTypes).insert(
        TestTypesCompanion.insert(
          id: type.id,
          name: type.name,
          isDefault: true,
          updatedAt: now,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
    for (final type in Catalog.defaultFertilizerTypes) {
      await into(fertilizerTypes).insert(
        FertilizerTypesCompanion.insert(
          id: type.id,
          name: type.name,
          isDefault: true,
          updatedAt: now,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  /// Убирает дубли типов по названию.
  /// Вызывается из mergeBundle после импорта/синхронизации — НЕ удалять.
  Future<void> dedupeTypeNames() async {
    await _dedupeTypeTable(
      typeTable: testTypes.actualTableName,
      typeId: testTypes.id.name,
      typeName: testTypes.name.name,
      typeDeleted: testTypes.deleted.name,
      typeUpdatedAt: testTypes.updatedAt.name,
      childTable: waterTests.actualTableName,
      childFK: waterTests.testTypeId.name,
    );
    await _dedupeTypeTable(
      typeTable: fertilizerTypes.actualTableName,
      typeId: fertilizerTypes.id.name,
      typeName: fertilizerTypes.name.name,
      typeDeleted: fertilizerTypes.deleted.name,
      typeUpdatedAt: fertilizerTypes.updatedAt.name,
      childTable: fertilizerApplications.actualTableName,
      childFK: fertilizerApplications.fertilizerTypeId.name,
    );
  }

  Future<void> _dedupeTypeTable({
    required String typeTable,
    required String typeId,
    required String typeName,
    required String typeDeleted,
    required String typeUpdatedAt,
    required String childTable,
    required String childFK,
  }) async {
    // UPDATE-ы выполняем, только если есть что исправлять: даже пустой
    // UPDATE уведомляет drift и провоцирует холостой push автосинка.
    final dupTypes = await customSelect(
      'SELECT 1 FROM "$typeTable" WHERE "$typeDeleted" = 0 '
      'GROUP BY "$typeName" HAVING COUNT(*) > 1 LIMIT 1',
    ).get();
    final mislinked = await customSelect(
      'SELECT 1 FROM "$childTable" c '
      'WHERE c."$childFK" IN (SELECT "$typeId" FROM "$typeTable") '
      'AND c."$childFK" <> ('
      'SELECT t2."$typeId" FROM "$typeTable" t2 '
      'WHERE t2."$typeName" = ('
      'SELECT t1."$typeName" FROM "$typeTable" t1 '
      'WHERE t1."$typeId" = c."$childFK") '
      'ORDER BY t2."$typeDeleted" ASC, t2."$typeId" ASC LIMIT 1) LIMIT 1',
    ).get();
    if (dupTypes.isEmpty && mislinked.isEmpty) return;

    // 1. Переводим записи на "канонический" тип с тем же названием.
    await customStatement('''
      UPDATE "$childTable"
      SET "$childFK" = (
        SELECT t2."$typeId"
        FROM "$typeTable" t2
        WHERE t2."$typeName" = (
          SELECT t1."$typeName"
          FROM "$typeTable" t1
          WHERE t1."$typeId" = "$childTable"."$childFK"
        )
        ORDER BY t2."$typeDeleted" ASC, t2."$typeId" ASC
        LIMIT 1
      )
      WHERE "$childFK" IN (
        SELECT "$typeId" FROM "$typeTable"
      );
    ''');

    // 2. Дубли помечаем удалёнными (tombstone), а НЕ стираем физически.
    // Иначе сервер при каждой синхронизации возвращает их обратно,
    // и счётчик "добавлено" растёт бесконечно.
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    await customStatement('''
      UPDATE "$typeTable"
      SET "$typeDeleted" = 1,
          "$typeUpdatedAt" = ?
      WHERE "$typeDeleted" = 0
        AND "$typeId" NOT IN (
          SELECT keep."$typeId"
          FROM "$typeTable" keep
          WHERE keep."$typeId" = (
            SELECT t2."$typeId"
            FROM "$typeTable" t2
            WHERE t2."$typeName" = keep."$typeName"
            ORDER BY t2."$typeDeleted" ASC, t2."$typeId" ASC
            LIMIT 1
          )
        );
    ''', [nowSeconds]);
  }
}