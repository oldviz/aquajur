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
  /// ВАЖНО: при обновлении существующего светильника непереданные
  /// привязки (HA entity, SLS устройство/канал) СОХРАНЯЮТСЯ. Форма
  /// аквариума ничего не знает об этих полях и не должна их затирать.
  /// Явная очистка привязки — только через [updateLightSwitch] /
  /// [updateLightSlsBinding].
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
    String? slsDev;
    var slsChannel = 'state';
    var schedules = '[]';
    if (id != null) {
      final existing = await (select(aquariumLights)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      switchEntityId ??= existing?.haSwitchEntityId;
      slsDev = existing?.slsDev;
      slsChannel = existing?.slsChannel ?? 'state';
      schedules = existing?.schedules ?? '[]';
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
        slsDev: Value(slsDev),
        slsChannel: Value(slsChannel),
        schedules: Value(schedules),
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

  /// Обновляет привязку SLS: адрес устройства и имя состояния канала.
  Future<void> updateLightSlsBinding(
    String lightId,
    String? dev,
    String channel,
  ) =>
      (update(aquariumLights)..where((t) => t.id.equals(lightId)))
          .write(AquariumLightsCompanion(
    slsDev: Value(dev),
    slsChannel: Value(channel.trim().isEmpty ? 'state' : channel.trim()),
    updatedAt: Value(DateTime.now()),
  ));

  /// Обновляет JSON-массив диапазонов расписания SLS.
  Future<void> updateLightSchedules(String lightId, String schedulesJson) =>
      (update(aquariumLights)..where((t) => t.id.equals(lightId)))
          .write(AquariumLightsCompanion(
    schedules: Value(schedulesJson),
    updatedAt: Value(DateTime.now()),
  ));

  Future<void> removeLight(String id) => softDeleteLight(id);
}