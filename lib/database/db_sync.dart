// lib/database/db_sync.dart
part of 'app_database.dart';

class _SyncTableTarget {
  final String table;
  final String idColumn;
  final String updatedAtColumn;
  final Future<void> Function(Map<String, dynamic> row) upsert;

  _SyncTableTarget({
    required this.table,
    required this.idColumn,
    required this.updatedAtColumn,
    required this.upsert,
  });
}

/// Общие настройки, которые синхронизируются между устройствами.
/// Лежат в sync_meta, но в отличие от deviceId/lastSyncAt
/// попадают в экспорт и на сервер.
const _sharedMetaKeys = ['haBaseUrl', 'haToken'];

extension DbSync on AppDatabase {
  List<String> get syncTables => [
        aquariums.actualTableName,
        aquariumLights.actualTableName,
        testTypes.actualTableName,
        waterTests.actualTableName,
        fertilizerTypes.actualTableName,
        fertilizerApplications.actualTableName,
        maintenanceRecords.actualTableName,
        hydrobionts.actualTableName,
        notes.actualTableName,
        supplies.actualTableName,
        temperatureReadings.actualTableName,
      ];

  Map<String, List<String>> get dateCols => {
        aquariums.actualTableName: [
          aquariums.createdAt.name,
          aquariums.updatedAt.name,
          aquariums.launchDate.name,
        ],
        aquariumLights.actualTableName: [aquariumLights.updatedAt.name],
        testTypes.actualTableName: [testTypes.updatedAt.name],
        waterTests.actualTableName: [
          waterTests.testDate.name,
          waterTests.updatedAt.name,
        ],
        fertilizerTypes.actualTableName: [fertilizerTypes.updatedAt.name],
        fertilizerApplications.actualTableName: [
          fertilizerApplications.actionDate.name,
          fertilizerApplications.updatedAt.name,
        ],
        maintenanceRecords.actualTableName: [
          maintenanceRecords.actionDate.name,
          maintenanceRecords.updatedAt.name,
        ],
        hydrobionts.actualTableName: [
          hydrobionts.actionDate.name,
          hydrobionts.updatedAt.name,
        ],
        notes.actualTableName: [
          notes.noteDate.name,
          notes.updatedAt.name,
        ],
        supplies.actualTableName: [
          supplies.purchaseDate.name,
          supplies.expiryDate.name,
          supplies.openedAt.name,
          supplies.updatedAt.name,
        ],
        temperatureReadings.actualTableName: [
          temperatureReadings.time.name,
          temperatureReadings.updatedAt.name,
        ],
      };

  Future<String> deviceId() async {
    final row = await (select(syncMeta)
          ..where((t) => t.key.equals('deviceId')))
        .getSingleOrNull();
    if (row != null) return row.value;
    final id = newId();
    await setMeta('deviceId', id);
    return id;
  }

  Future<void> setMeta(String k, String v) => into(syncMeta).insert(
        SyncMetaCompanion.insert(key: k, value: v),
        mode: InsertMode.insertOrReplace,
      );

  Future<String?> getMeta(String k) async =>
      (await (select(syncMeta)..where((t) => t.key.equals(k)))
          .getSingleOrNull())
          ?.value;

  Future<Map<String, dynamic>> exportBundle() async {
    final out = <String, dynamic>{
      'format': 1,
      'deviceId': await deviceId(),
      'exportedAt': DateTime.now().toIso8601String(),
    };

    for (final t in syncTables) {
      final rows = await customSelect('SELECT * FROM "$t"').get();
      final cols = dateCols[t]!;
      out[t] = [
        for (final r in rows)
          {
            for (final e in r.data.entries)
              e.key: (cols.contains(e.key) && e.value is int)
                  ? DateTime.fromMillisecondsSinceEpoch(
                          (e.value as int) * 1000)
                      .toIso8601String()
                  : e.value,
          },
      ];
    }
    // Общие настройки (сервер HA) — синхронизируются между устройствами.
    // Ключи с пустыми значениями тоже передаются, чтобы очистка
    // на одном устройстве применялась на остальных.
    final shared = <String, dynamic>{};
    for (final k in _sharedMetaKeys) {
      shared[k] = await getMeta(k);
    }
    out['shared_meta'] = shared;

    return out;
  }

  Future<SyncReport> mergeBundle(Map<String, dynamic> bundle) async {
    var ins = 0, upd = 0, skip = 0, skipNewer = 0, skipInvalid = 0;
    final byTable = <String, TableSyncStats>{};
    final changes = <SyncChange>[];
    final targets = _syncTargets();

    // Справочники имён для человекочитаемого журнала.
    final testTypeNames = <String, String>{
      for (final t in await select(testTypes).get()) t.id: t.name,
    };
    final fertTypeNames = <String, String>{
      for (final t in await select(fertilizerTypes).get()) t.id: t.name,
    };
    final aquariumNames = <String, String>{
      for (final a in await select(aquariums).get()) a.id: a.name,
    };

    await transaction(() async {
      for (final target in targets) {
        var tIns = 0, tUpd = 0, tSkip = 0;
        final rows = (bundle[target.table] as List?) ?? const [];

        for (final raw in rows) {
          if (raw is! Map) {
            skip++; skipInvalid++; tSkip++;
            continue;
          }
          final row = Map<String, dynamic>.from(raw);
          final id = _asString(row[target.idColumn]);
          if (id.isEmpty) {
            skip++; skipInvalid++; tSkip++;
            continue;
          }

          final incoming = _asUnixSeconds(row[target.updatedAtColumn]);
          final existing = await customSelect(
            'SELECT * FROM "${target.table}" '
            'WHERE "${target.idColumn}" = ? LIMIT 1',
            variables: [Variable.withString(id)],
          ).get();
          final localRow = existing.isEmpty ? null : existing.first.data;
          final local = localRow == null
              ? null
              : _asUnixSeconds(localRow[target.updatedAtColumn]);

          if (local == null || incoming > local) {
            await target.upsert(row);
            final isDelete = _asBool(row['deleted']);
            final op = isDelete
                ? 'delete'
                : (local == null ? 'add' : 'update');

            changes.add(SyncChange(
              table: target.table,
              recordId: id,
              operation: op,
              summary: describeSyncRow(
                target.table,
                row,
                testTypeNames: testTypeNames,
                fertTypeNames: fertTypeNames,
                aquariumNames: aquariumNames,
              ),
              previous: localRow == null
                  ? null
                  : describeSyncRow(
                      target.table,
                      localRow,
                      testTypeNames: testTypeNames,
                      fertTypeNames: fertTypeNames,
                      aquariumNames: aquariumNames,
                    ),
            ));

            if (local == null) { ins++; tIns++; } else { upd++; tUpd++; }
          } else {
            skip++; skipNewer++; tSkip++;
          }
        }

        if (tIns > 0 || tUpd > 0 || tSkip > 0) {
          byTable[target.table] = TableSyncStats(
            inserted: tIns, updated: tUpd, skipped: tSkip,
          );
        }
      }
    });

    // Общие настройки: применяем только известные ключи.
    // Старые бэкапы без 'shared_meta' ничего не трогают.
    final shared = bundle['shared_meta'];
    if (shared is Map) {
      var sharedChanged = false;
      for (final key in _sharedMetaKeys) {
        if (!shared.containsKey(key)) continue;
        final incomingValue = shared[key]?.toString() ?? '';
        final localValue = await getMeta(key) ?? '';
        if (incomingValue != localValue) {
          await setMeta(key, incomingValue);
          sharedChanged = true;
        }
      }
      if (sharedChanged) {
        changes.add(const SyncChange(
          table: 'shared_meta',
          recordId: 'shared',
          operation: 'update',
          summary: 'Общие настройки (сервер Home Assistant)',
        ));
      }
    }

    await dedupeTypeNames();

    return SyncReport(
      ins, upd, skip,
      skippedNewerLocal: skipNewer,
      skippedInvalid: skipInvalid,
      byTable: byTable,
      changes: changes,
    );
  }

  List<_SyncTableTarget> _syncTargets() {
    return [
        _SyncTableTarget(
        table: aquariums.actualTableName,
        idColumn: aquariums.id.name,
        updatedAtColumn: aquariums.updatedAt.name,
        upsert: (row) async {
          final id = _asString(row[aquariums.id.name]);
          final localRow = await getAquariumById(id);

          var companion = _aquariumFromRow(row);

          if (localRow != null) {
            // Защищаем локальные значения ТОЛЬКО если во входящем наборе
            // вообще нет колонки (бэкап со старой версии).
            // Колонка есть, но пустая = осознанная очистка — применяем.
            if (!row.containsKey(aquariums.haBaseUrl.name) &&
                localRow.haBaseUrl != null &&
                localRow.haBaseUrl!.isNotEmpty) {
              companion = companion.copyWith(
                haBaseUrl: Value(localRow.haBaseUrl),
              );
            }
            if (!row.containsKey(aquariums.haAccessToken.name) &&
                localRow.haAccessToken != null &&
                localRow.haAccessToken!.isNotEmpty) {
              companion = companion.copyWith(
                haAccessToken: Value(localRow.haAccessToken),
              );
            }
            if (!row.containsKey(aquariums.haTempEntityId.name) &&
                localRow.haTempEntityId != null &&
                localRow.haTempEntityId!.isNotEmpty) {
              companion = companion.copyWith(
                haTempEntityId: Value(localRow.haTempEntityId),
              );
            }
          }

          await into(aquariums).insert(
            companion,
            mode: InsertMode.insertOrReplace,
          );
        },
      ),
      _SyncTableTarget(
        table: aquariumLights.actualTableName,
        idColumn: aquariumLights.id.name,
        updatedAtColumn: aquariumLights.updatedAt.name,
        upsert: (row) async {
          var companion = _lightFromRow(row);

          // Старые бэкапы не знают колонок привязок — не затираем их.
          final missingHa =
              !row.containsKey(aquariumLights.haSwitchEntityId.name);
          final missingSlsDev =
              !row.containsKey(aquariumLights.slsDev.name);
          final missingSlsChannel =
              !row.containsKey(aquariumLights.slsChannel.name);
          final missingSchedules =
              !row.containsKey(aquariumLights.schedules.name);
          if (missingHa || missingSlsDev || missingSlsChannel ||
              missingSchedules) {
            final lightId = _asString(row[aquariumLights.id.name]);
            final local = await (select(aquariumLights)
                  ..where((t) => t.id.equals(lightId)))
                .getSingleOrNull();
            if (local != null) {
              if (missingHa &&
                  local.haSwitchEntityId != null &&
                  local.haSwitchEntityId!.isNotEmpty) {
                companion = companion.copyWith(
                  haSwitchEntityId: Value(local.haSwitchEntityId),
                );
              }
              if (missingSlsDev &&
                  local.slsDev != null &&
                  local.slsDev!.isNotEmpty) {
                companion = companion.copyWith(slsDev: Value(local.slsDev));
              }
              if (missingSlsChannel) {
                companion = companion.copyWith(
                  slsChannel: Value(local.slsChannel),
                );
              }
              if (missingSchedules) {
                companion = companion.copyWith(
                  schedules: Value(local.schedules),
                );
              }
            }
          }

          await into(aquariumLights).insert(
            companion,
            mode: InsertMode.insertOrReplace,
          );
        },
      ),
      _SyncTableTarget(
        table: testTypes.actualTableName,
        idColumn: testTypes.id.name,
        updatedAtColumn: testTypes.updatedAt.name,
        upsert: (row) async => into(testTypes)
            .insert(_testTypeFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: waterTests.actualTableName,
        idColumn: waterTests.id.name,
        updatedAtColumn: waterTests.updatedAt.name,
        upsert: (row) async => into(waterTests)
            .insert(_waterTestFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: fertilizerTypes.actualTableName,
        idColumn: fertilizerTypes.id.name,
        updatedAtColumn: fertilizerTypes.updatedAt.name,
        upsert: (row) async => into(fertilizerTypes)
            .insert(_fertilizerTypeFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: fertilizerApplications.actualTableName,
        idColumn: fertilizerApplications.id.name,
        updatedAtColumn: fertilizerApplications.updatedAt.name,
        upsert: (row) async => into(fertilizerApplications).insert(
            _fertilizerApplicationFromRow(row),
            mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: maintenanceRecords.actualTableName,
        idColumn: maintenanceRecords.id.name,
        updatedAtColumn: maintenanceRecords.updatedAt.name,
        upsert: (row) async => into(maintenanceRecords).insert(
            _maintenanceRecordFromRow(row),
            mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: hydrobionts.actualTableName,
        idColumn: hydrobionts.id.name,
        updatedAtColumn: hydrobionts.updatedAt.name,
        upsert: (row) async => into(hydrobionts)
            .insert(_hydrobiontFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: notes.actualTableName,
        idColumn: notes.id.name,
        updatedAtColumn: notes.updatedAt.name,
        upsert: (row) async => into(notes)
            .insert(_noteFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: supplies.actualTableName,
        idColumn: supplies.id.name,
        updatedAtColumn: supplies.updatedAt.name,
        upsert: (row) async => into(supplies)
            .insert(_supplyFromRow(row), mode: InsertMode.insertOrReplace),
      ),
      _SyncTableTarget(
        table: temperatureReadings.actualTableName,
        idColumn: temperatureReadings.id.name,
        updatedAtColumn: temperatureReadings.updatedAt.name,
        upsert: (row) async => into(temperatureReadings).insert(
          _readingFromRow(row),
          mode: InsertMode.insertOrReplace,
        ),
      ),
    ];
  }

  TemperatureReadingsCompanion _readingFromRow(Map<String, dynamic> row) {
    return TemperatureReadingsCompanion.insert(
      id: _asString(row[temperatureReadings.id.name]),
      aquariumId: _asString(row[temperatureReadings.aquariumId.name]),
      time: _asDate(row[temperatureReadings.time.name]),
      value: _asDouble(row[temperatureReadings.value.name]),
      updatedAt: _asDate(row[temperatureReadings.updatedAt.name]),
      deleted: Value(_asBool(row[temperatureReadings.deleted.name])),
    );
  }

  SuppliesCompanion _supplyFromRow(Map<String, dynamic> row) {
    return SuppliesCompanion.insert(
      id: _asString(row[supplies.id.name]),
      name: _asString(row[supplies.name.name]),
      supplyType: _asString(row[supplies.supplyType.name]),
      purchaseDate: _asDate(row[supplies.purchaseDate.name]),
      expiryDate: _asDate(row[supplies.expiryDate.name]),
      openedAt: Value(_asNullableDate(row[supplies.openedAt.name])),
      shelfLifeMonths: Value(row[supplies.shelfLifeMonths.name] == null
          ? null
          : _asInt(row[supplies.shelfLifeMonths.name])),
      packageSize: Value(row[supplies.packageSize.name] == null
          ? null
          : _asDouble(row[supplies.packageSize.name])),
      packageUnit: Value(
          _asStringOrNull(row[supplies.packageUnit.name]) ?? 'g'),
      barcode: Value(_asStringOrNull(row[supplies.barcode.name]) ?? ''),
      remind: Value(row[supplies.remind.name] == null
          ? true
          : _asBool(row[supplies.remind.name])),
      archived: Value(row[supplies.archived.name] == null
          ? false
          : _asBool(row[supplies.archived.name])),
      updatedAt: _asDate(row[supplies.updatedAt.name]),
      deleted: Value(_asBool(row[supplies.deleted.name])),
    );
  }

  AquariumsCompanion _aquariumFromRow(Map<String, dynamic> row) {
    return AquariumsCompanion.insert(
      id: _asString(row[aquariums.id.name]),
      name: _asString(row[aquariums.name.name]),
      volume: _asInt(row[aquariums.volume.name]),
      lengthCm: _asDouble(row[aquariums.lengthCm.name]),
      widthCm: _asDouble(row[aquariums.widthCm.name]),
      heightCm: _asDouble(row[aquariums.heightCm.name]),
      glassThicknessMm: Value(_asDouble(row[aquariums.glassThicknessMm.name])),
      airGapCm: Value(_asDouble(row[aquariums.airGapCm.name])),
      substrateHeightCm: Value(_asDouble(row[aquariums.substrateHeightCm.name])),
      substrateDisplacementFactor:
          Value(_asDouble(row[aquariums.substrateDisplacementFactor.name])),
      haBaseUrl: Value(_asStringOrNull(row[aquariums.haBaseUrl.name])),
      haAccessToken: Value(_asStringOrNull(row[aquariums.haAccessToken.name])),
      haTempEntityId: Value(_asStringOrNull(row[aquariums.haTempEntityId.name])),
      launchDate: Value(_asNullableDate(row[aquariums.launchDate.name])),
      createdAt: _asDate(row[aquariums.createdAt.name]),
      updatedAt: _asDate(row[aquariums.updatedAt.name]),
      deleted: Value(_asBool(row[aquariums.deleted.name])),
    );
  }

  AquariumLightsCompanion _lightFromRow(Map<String, dynamic> row) {
    return AquariumLightsCompanion.insert(
      id: _asString(row[aquariumLights.id.name]),
      aquariumId: _asString(row[aquariumLights.aquariumId.name]),
      lightType: _asString(row[aquariumLights.lightType.name]),
      powerW: _asDouble(row[aquariumLights.powerW.name]),
      startTime: _asString(row[aquariumLights.startTime.name]),
      endTime: _asString(row[aquariumLights.endTime.name]),
      haSwitchEntityId: Value(_asStringOrNull(row[aquariumLights.haSwitchEntityId.name])),
      slsDev: Value(_asStringOrNull(row[aquariumLights.slsDev.name])),
      slsChannel: Value(
          _asStringOrNull(row[aquariumLights.slsChannel.name]) ?? 'state'),
      schedules: Value(
          _asStringOrNull(row[aquariumLights.schedules.name]) ?? '[]'),
      updatedAt: _asDate(row[aquariumLights.updatedAt.name]),
      deleted: Value(_asBool(row[aquariumLights.deleted.name])),
    );
  }

  TestTypesCompanion _testTypeFromRow(Map<String, dynamic> row) {
    return TestTypesCompanion.insert(
      id: _asString(row[testTypes.id.name]),
      name: _asString(row[testTypes.name.name]),
      isDefault: _asBool(row[testTypes.isDefault.name]),
      updatedAt: _asDate(row[testTypes.updatedAt.name]),
      deleted: Value(_asBool(row[testTypes.deleted.name])),
    );
  }

  WaterTestsCompanion _waterTestFromRow(Map<String, dynamic> row) {
    return WaterTestsCompanion.insert(
      id: _asString(row[waterTests.id.name]),
      aquariumId: _asString(row[waterTests.aquariumId.name]),
      testTypeId: _asString(row[waterTests.testTypeId.name]),
      value: _asString(row[waterTests.value.name]),
      testDate: _asDate(row[waterTests.testDate.name]),
      updatedAt: _asDate(row[waterTests.updatedAt.name]),
      deleted: Value(_asBool(row[waterTests.deleted.name])),
    );
  }

  FertilizerTypesCompanion _fertilizerTypeFromRow(Map<String, dynamic> row) {
    return FertilizerTypesCompanion.insert(
      id: _asString(row[fertilizerTypes.id.name]),
      name: _asString(row[fertilizerTypes.name.name]),
      isDefault: _asBool(row[fertilizerTypes.isDefault.name]),
      updatedAt: _asDate(row[fertilizerTypes.updatedAt.name]),
      deleted: Value(_asBool(row[fertilizerTypes.deleted.name])),
    );
  }

  FertilizerApplicationsCompanion _fertilizerApplicationFromRow(
      Map<String, dynamic> row) {
    return FertilizerApplicationsCompanion.insert(
      id: _asString(row[fertilizerApplications.id.name]),
      aquariumId: _asString(row[fertilizerApplications.aquariumId.name]),
      fertilizerTypeId:
          _asString(row[fertilizerApplications.fertilizerTypeId.name]),
      dosage: _asDouble(row[fertilizerApplications.dosage.name]),
      totalAmount: _asDouble(row[fertilizerApplications.totalAmount.name]),
      actionDate: _asDate(row[fertilizerApplications.actionDate.name]),
      updatedAt: _asDate(row[fertilizerApplications.updatedAt.name]),
      deleted: Value(_asBool(row[fertilizerApplications.deleted.name])),
    );
  }

  MaintenanceRecordsCompanion _maintenanceRecordFromRow(
      Map<String, dynamic> row) {
    return MaintenanceRecordsCompanion.insert(
      id: _asString(row[maintenanceRecords.id.name]),
      aquariumId: _asString(row[maintenanceRecords.aquariumId.name]),
      maintenanceType: _asString(row[maintenanceRecords.maintenanceType.name]),
      volumeOrAmount: _asDouble(row[maintenanceRecords.volumeOrAmount.name]),
      actionDate: _asDate(row[maintenanceRecords.actionDate.name]),
      updatedAt: _asDate(row[maintenanceRecords.updatedAt.name]),
      deleted: Value(_asBool(row[maintenanceRecords.deleted.name])),
    );
  }

  HydrobiontsCompanion _hydrobiontFromRow(Map<String, dynamic> row) {
    final action = _asString(row[hydrobionts.action.name]);
    return HydrobiontsCompanion.insert(
      id: _asString(row[hydrobionts.id.name]),
      aquariumId: _asString(row[hydrobionts.aquariumId.name]),
      species: _asString(row[hydrobionts.species.name]),
      quantity: _asInt(row[hydrobionts.quantity.name]),
      action: action,
      // Старые бандлы без причины — обобщённая по направлению.
      reason: Value(normalizeReason(
          row[hydrobionts.reason.name] as String?, action)),
      hydrobiontType: _asString(row[hydrobionts.hydrobiontType.name]),
      actionDate: _asDate(row[hydrobionts.actionDate.name]),
      updatedAt: _asDate(row[hydrobionts.updatedAt.name]),
      deleted: Value(_asBool(row[hydrobionts.deleted.name])),
    );
  }

  NotesCompanion _noteFromRow(Map<String, dynamic> row) {
    return NotesCompanion.insert(
      id: _asString(row[notes.id.name]),
      aquariumId: _asString(row[notes.aquariumId.name]),
      content: _asString(row[notes.content.name]),
      noteDate: _asDate(row[notes.noteDate.name]),
      updatedAt: _asDate(row[notes.updatedAt.name]),
      deleted: Value(_asBool(row[notes.deleted.name])),
    );
  }
}

String _asString(dynamic value) {
  if (value == null) return '';
  if (value is String) return value;
  return value.toString();
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is bool) return value ? 1 : 0;
  if (value is num) return value.toInt();
  if (value is String) {
    final asInt = int.tryParse(value);
    if (asInt != null) return asInt;
    final asNum = num.tryParse(value.replaceAll(',', '.'));
    if (asNum != null) return asNum.toInt();
  }
  return 0;
}

double _asDouble(dynamic value) {
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is bool) return value ? 1.0 : 0.0;
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.replaceAll(',', '.'));
    if (parsed != null) return parsed;
  }
  return 0.0;
}

bool _asBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final n = value.trim().toLowerCase();
    return n == '1' || n == 'true' || n == 'yes' || n == 'да';
  }
  return false;
}

DateTime _asDate(dynamic value) {
  if (value == null) return DateTime.now();
  if (value is DateTime) return value;
  if (value is int) {
    final ms = value > 100000000000 ? value : value * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is num) {
    final i = value.toInt();
    final ms = i > 100000000000 ? i : i * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
    final asNum = num.tryParse(value.replaceAll(',', '.'));
    if (asNum != null) {
      final i = asNum.toInt();
      final ms = i > 100000000000 ? i : i * 1000;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
  }
  return DateTime.now();
}

DateTime? _asNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is String && value.trim().isEmpty) return null;
  if (value is int && value == 0) return null;
  if (value is num && value == 0) return null;
  return _asDate(value);
}

int _asUnixSeconds(dynamic value) {
  if (value == null) return 0;
  if (value is DateTime) return value.millisecondsSinceEpoch ~/ 1000;
  if (value is int) return value > 100000000000 ? value ~/ 1000 : value;
  if (value is num) {
    final i = value.toInt();
    return i > 100000000000 ? i ~/ 1000 : i;
  }
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.millisecondsSinceEpoch ~/ 1000;
    final asNum = num.tryParse(value.replaceAll(',', '.'));
    if (asNum != null) {
      final i = asNum.toInt();
      return i > 100000000000 ? i ~/ 1000 : i;
    }
  }
  return 0;
}

String? _asStringOrNull(dynamic value) {
  if (value == null) return null;
  final str = _asString(value);
  return str.isEmpty ? null : str;
}