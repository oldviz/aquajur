part of 'app_database.dart';

extension LightsRepo on AppDatabase {
  Future<void> softDeleteLight(String id) =>
      (update(aquariumLights)..where((t) => t.id.equals(id)))
          .write(AquariumLightsCompanion(
    deleted: const Value(true),
    updatedAt: Value(DateTime.now()),
  ));

  Future<List<AquariumLight>> lightsOf(String aquariumId) =>
      (select(aquariumLights)
            ..where((t) =>
                t.aquariumId.equals(aquariumId) & t.deleted.equals(false)))
          .get();

  /// Сохраняет светильник и возвращает его фактический id.
  ///
  /// ВАЖНО: при обновлении существующего светильника, если
  /// [haSwitchEntityId] не передан (null), текущая привязка выключателя
  /// СОХРАНЯЕТСЯ. Форма аквариума ничего не знает об этом поле и не
  /// должна его затирать. Явная очистка привязки — только через
  /// [updateLightSwitch].
  Future<String> upsertLight(
    String aquariumId,
    String? id,
    String type,
    double power,
    String start,
    String end, {
    String? haSwitchEntityId,
  }) async {
    final now = DateTime.now();
    final lightId = id ?? newId();

    var switchEntityId = haSwitchEntityId;
    if (id != null && haSwitchEntityId == null) {
      final existing = await (select(aquariumLights)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      switchEntityId = existing?.haSwitchEntityId;
    }

    await into(aquariumLights).insert(
      AquariumLightsCompanion.insert(
        id: lightId,
        aquariumId: aquariumId,
        lightType: type,
        powerW: power,
        startTime: start,
        endTime: end,
        haSwitchEntityId: Value(switchEntityId),
        updatedAt: now,
        deleted: const Value(false),
      ),
      mode: InsertMode.insertOrReplace,
    );

    return lightId;
  }

  /// Обновляет только привязку выключателя HA у светильника.
  Future<void> updateLightSwitch(String lightId, String? entityId) =>
      (update(aquariumLights)..where((t) => t.id.equals(lightId)))
          .write(AquariumLightsCompanion(
    haSwitchEntityId: Value(entityId),
    updatedAt: Value(DateTime.now()),
  ));

  /// Обновляет только адрес устройства света в SLS-шлюзе.
  Future<void> updateLightSlsDev(String lightId, String? dev) =>
      (update(aquariumLights)..where((t) => t.id.equals(lightId)))
          .write(AquariumLightsCompanion(
    slsDev: Value(dev),
    updatedAt: Value(DateTime.now()),
  ));

  Future<void> removeLight(String id) => softDeleteLight(id);
}