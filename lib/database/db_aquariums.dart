part of 'app_database.dart';

extension AquariumsRepo on AppDatabase {
  /// Возвращает аквариум по ID или null, если не найден.
  Future<Aquarium?> getAquariumById(String id) async {
    return (select(aquariums)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Последняя активность считается одним SQL-запросом (MAX по пяти
  /// таблицам), а не вычиткой всех строк в Dart.
  Selectable<QueryRow> _tilesQuery() {
    final activity = [
      (
        table: waterTests.actualTableName,
        aquariumId: waterTests.aquariumId.name,
        updatedAt: waterTests.updatedAt.name,
        deleted: waterTests.deleted.name,
      ),
      (
        table: maintenanceRecords.actualTableName,
        aquariumId: maintenanceRecords.aquariumId.name,
        updatedAt: maintenanceRecords.updatedAt.name,
        deleted: maintenanceRecords.deleted.name,
      ),
      (
        table: fertilizerApplications.actualTableName,
        aquariumId: fertilizerApplications.aquariumId.name,
        updatedAt: fertilizerApplications.updatedAt.name,
        deleted: fertilizerApplications.deleted.name,
      ),
      (
        table: hydrobionts.actualTableName,
        aquariumId: hydrobionts.aquariumId.name,
        updatedAt: hydrobionts.updatedAt.name,
        deleted: hydrobionts.deleted.name,
      ),
      (
        table: notes.actualTableName,
        aquariumId: notes.aquariumId.name,
        updatedAt: notes.updatedAt.name,
        deleted: notes.deleted.name,
      ),
    ];
    final union = activity
        .map((t) => 'SELECT "${t.updatedAt}" AS m '
            'FROM "${t.table}" '
            'WHERE "${t.aquariumId}" = a."${aquariums.id.name}" '
            'AND "${t.deleted}" = 0')
        .join(' UNION ALL ');

    // readsFrom: стрим должен обновляться и при изменении записей,
    // а не только самих аквариумов.
    return customSelect(
      'SELECT a.*, (SELECT MAX(m) FROM ($union)) AS last_activity '
      'FROM "${aquariums.actualTableName}" a '
      'WHERE a."${aquariums.deleted.name}" = 0 '
      'ORDER BY a."${aquariums.createdAt.name}" DESC',
      readsFrom: {
        aquariums,
        waterTests,
        maintenanceRecords,
        fertilizerApplications,
        hydrobionts,
        notes,
      },
    );
  }

  List<AquariumTileData> _mapTiles(List<QueryRow> rows) => [
        for (final r in rows)
          AquariumTileData(
            aquariums.map(r.data),
            r.readNullable<DateTime>('last_activity'),
          ),
      ];

  Stream<List<AquariumTileData>> watchTiles() =>
      _tilesQuery().watch().map(_mapTiles);

  Future<List<AquariumTileData>> tilesOnce() =>
      _tilesQuery().get().then(_mapTiles);

  Future<String> createAquarium({
    required String name,
    required int volume,
    required double l,
    required double w,
    required double h,
    DateTime? launchDate,
    required double glassThicknessMm,
    required double airGapCm,
    required double substrateHeightCm,
    required double substrateDisplacementFactor,
    String? haBaseUrl,
    String? haAccessToken,
    String? haTempEntityId,
  }) async {
    final id = newId();
    final now = DateTime.now();

    await into(aquariums).insert(
      AquariumsCompanion.insert(
        id: id,
        name: name,
        volume: volume,
        lengthCm: l,
        widthCm: w,
        heightCm: h,
        glassThicknessMm: Value(glassThicknessMm),
        airGapCm: Value(airGapCm),
        substrateHeightCm: Value(substrateHeightCm),
        substrateDisplacementFactor: Value(substrateDisplacementFactor),
        launchDate: Value(launchDate),
        createdAt: now,
        updatedAt: now,
        deleted: const Value(false),
        haBaseUrl: Value(haBaseUrl),
        haAccessToken: Value(haAccessToken),
        haTempEntityId: Value(haTempEntityId),
      ),
    );

    return id;
  }

  /// Обновляет ТОЛЬКО название и дату запуска.
  /// Остальные колонки не трогаются.
  Future<void> updateAquariumCore(
    String id, {
    required String name,
    DateTime? launchDate,
  }) {
    return (update(aquariums)..where((t) => t.id.equals(id))).write(
      AquariumsCompanion(
        name: Value(name),
        launchDate: Value(launchDate),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Обновляет ТОЛЬКО физические параметры (размеры, объём, стекло,
  /// зазор, грунт). Используется экраном «Параметры аквариума».
  Future<void> updateAquariumParams(
    String id, {
    required int volume,
    required double l,
    required double w,
    required double h,
    required double glassThicknessMm,
    required double airGapCm,
    required double substrateHeightCm,
    required double substrateDisplacementFactor,
  }) {
    return (update(aquariums)..where((t) => t.id.equals(id))).write(
      AquariumsCompanion(
        volume: Value(volume),
        lengthCm: Value(l),
        widthCm: Value(w),
        heightCm: Value(h),
        glassThicknessMm: Value(glassThicknessMm),
        airGapCm: Value(airGapCm),
        substrateHeightCm: Value(substrateHeightCm),
        substrateDisplacementFactor: Value(substrateDisplacementFactor),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Обновляет ТОЛЬКО настройки умного дома (бэкенд + поля HA и SLS).
  /// Поля неактивного бэкенда сохраняются — переключение не теряет данные.
  Future<void> updateAquariumSmart(
    String id, {
    required String smartBackend,
    String? haBaseUrl,
    String? haAccessToken,
    String? haTempEntityId,
    String? slsBaseUrl,
    String? slsToken,
    String? slsTempDev,
  }) {
    return (update(aquariums)..where((t) => t.id.equals(id))).write(
      AquariumsCompanion(
        smartBackend: Value(smartBackend),
        haBaseUrl: Value(haBaseUrl),
        haAccessToken: Value(haAccessToken),
        haTempEntityId: Value(haTempEntityId),
        slsBaseUrl: Value(slsBaseUrl),
        slsToken: Value(slsToken),
        slsTempDev: Value(slsTempDev),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteAquarium(String id) async {
    final now = DateTime.now();

    await (update(aquariums)..where((t) => t.id.equals(id)))
        .write(AquariumsCompanion(
      deleted: const Value(true),
      updatedAt: Value(now),
    ));

    final lights = await (select(aquariumLights)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final l in lights) {
      await softDeleteLight(l.id);
    }

    final tests = await (select(waterTests)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final t in tests) {
      await softDeleteTest(t.id);
    }

    final maint = await (select(maintenanceRecords)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final m in maint) {
      await softDeleteMaintenance(m.id);
    }

    final fert = await (select(fertilizerApplications)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final f in fert) {
      await softDeleteFertilizer(f.id);
    }

    final hydro = await (select(hydrobionts)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final h in hydro) {
      await softDeleteHydrobiont(h.id);
    }

    final notesList = await (select(notes)
          ..where((t) => t.aquariumId.equals(id)))
        .get();
    for (final n in notesList) {
      await softDeleteNote(n.id);
    }
  }
}