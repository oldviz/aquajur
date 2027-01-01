// lib/database/app_database.dart
import 'dart:async';
import 'package:drift/drift.dart';
import 'connection_native.dart'
    if (dart.library.js_interop) 'connection_web.dart';
import '../core/catalog.dart';
import '../core/hydrobiont_reasons.dart';
import '../core/notifications.dart';
import '../core/util.dart';
import 'tables.dart';

part 'app_database.g.dart';
part 'db_models.dart';
part 'db_migrations.dart';
part 'db_sync.dart';
part 'db_aquariums.dart';
part 'db_lights.dart';
part 'db_tests.dart';
part 'db_fertilizers.dart';
part 'db_maintenance.dart';
part 'db_hydrobionts.dart';
part 'db_notes.dart';
part 'db_notifications.dart';
part 'db_supplies.dart';
part 'db_temperature_readings.dart';

@DriftDatabase(
  tables: [
    Aquariums,
    AquariumLights,
    TestTypes,
    WaterTests,
    FertilizerTypes,
    FertilizerApplications,
    MaintenanceRecords,
    Hydrobionts,
    Notes,
    Supplies,
    TemperatureReadings,
    SyncMeta,
    NotificationRules,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  /// 12 — базовая схема.
  /// 13 — колонка ha_switch_entity_id у светильников.
  /// 14 — узкие диапазоны pH отдельными типами (промежуточный вариант).
  /// 15 — universal pH был переименован в «pH 5-9».
  /// 16 — снова ОДИН тест «pH: Кислотность»; диапазоны выбираются
  ///      переключателем внутри теста, отдельные типы pH удалены,
  ///      их измерения перенесены на единый pH.
  /// 17 — таблица правил напоминаний (NotificationRules).
  /// 18 — причина движения обитателей (Hydrobionts.reason);
  ///      старым записям присваивается обобщённая по направлению.
  /// 19 — запасы (Supplies): корма/тесты/лекарства со сроками годности.
  /// 20 — ёмкость упаковки запасов (packageSize/packageUnit).
  /// 21 — бэкенд умного дома (HA/SLS) и поля SLS у аквариумов/светильников.
  /// 22 — архив показаний температуры (TemperatureReadings) для SLS.
  /// 23 — канал реле SLS у светильников (slsChannel).
  /// 24 — несколько диапазонов расписания света (schedules JSON).
  @override
  int get schemaVersion => 24;

  /// Имя единого теста pH. Должно совпадать с Catalog.
  static const String phTypeName = 'pH: Кислотность';

  /// Типы pH, которые больше не используются.
  static const List<String> obsoletePhTypeIds = [
    'def_test_ph5',
    'def_test_ph6',
    'def_test_ph7',
    'def_test_ph8',
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await seedDefaults();
          await seedNotificationDefaults();
        },
        onUpgrade: (m, from, to) async {
          if (from < 13) {
            await m.addColumn(aquariumLights, aquariumLights.haSwitchEntityId);
          }

          if (from < 14) {
            final now = DateTime.now();
            for (final type in Catalog.defaultTestTypes) {
              if (!type.id.startsWith('def_test_ph')) continue;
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
          }

          if (from < 15) {
            final now = DateTime.now();
            await into(testTypes).insert(
              TestTypesCompanion.insert(
                id: 'def_test_ph',
                name: 'pH 5-9: Кислотность',
                isDefault: true,
                updatedAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
            await (update(testTypes)
                  ..where((t) => t.id.equals('def_test_ph')))
                .write(
              TestTypesCompanion(
                name: const Value('pH 5-9: Кислотность'),
                updatedAt: Value(now),
              ),
            );
            await (update(waterTests)
                  ..where((t) => t.testTypeId.equals('def_test_ph5')))
                .write(
              WaterTestsCompanion(
                testTypeId: const Value('def_test_ph'),
                updatedAt: Value(now),
              ),
            );
            await (update(testTypes)
                  ..where((t) => t.id.equals('def_test_ph5')))
                .write(
              TestTypesCompanion(
                deleted: const Value(true),
                updatedAt: Value(now),
              ),
            );
          }

          if (from < 16) {
            final now = DateTime.now();

            // 1. Единый тест pH должен существовать и быть активным.
            await into(testTypes).insert(
              TestTypesCompanion.insert(
                id: 'def_test_ph',
                name: phTypeName,
                isDefault: true,
                updatedAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
            await (update(testTypes)
                  ..where((t) => t.id.equals('def_test_ph')))
                .write(
              TestTypesCompanion(
                name: const Value(phTypeName),
                deleted: const Value(false),
                updatedAt: Value(now),
              ),
            );

            // 2. Все измерения узких диапазонов переносим на единый pH,
            // чтобы история не потерялась.
            await (update(waterTests)
                  ..where((t) => t.testTypeId.isIn(obsoletePhTypeIds)))
                .write(
              WaterTestsCompanion(
                testTypeId: const Value('def_test_ph'),
                updatedAt: Value(now),
              ),
            );

            // 3. Сами типы помечаем удалёнными (tombstone), а НЕ стираем
            // физически — иначе сервер синхронизации вернёт их обратно.
            await (update(testTypes)
                  ..where((t) => t.id.isIn(obsoletePhTypeIds)))
                .write(
              TestTypesCompanion(
                deleted: const Value(true),
                updatedAt: Value(now),
              ),
            );
          }

          if (from < 17) {
            await m.create(notificationRules);
            await seedNotificationDefaults();
          }

          if (from < 18) {
            await m.addColumn(hydrobionts, hydrobionts.reason);
            await customStatement(
              "UPDATE hydrobionts SET reason = "
              "CASE WHEN action = 'removed' THEN 'rehome' ELSE 'stock' END "
              "WHERE reason = ''",
            );
          }

          if (from < 19) {
            await m.create(supplies);
          }

          if (from < 20) {
            // При переходе 17→20 таблица создаётся выше уже с новой
            // схемой — колонки добавляем только если их ещё нет.
            final cols =
                await customSelect("PRAGMA table_info('supplies')").get();
            final names = cols.map((r) => r.data['name']).toSet();
            if (!names.contains('package_size')) {
              await m.addColumn(supplies, supplies.packageSize);
            }
            if (!names.contains('package_unit')) {
              await m.addColumn(supplies, supplies.packageUnit);
            }
          }

          if (from < 21) {
            // Как и выше: при создании таблиц с нуля колонки уже есть.
            final aqCols =
                await customSelect("PRAGMA table_info('aquariums')").get();
            final aqNames = aqCols.map((r) => r.data['name']).toSet();
            if (!aqNames.contains('smart_backend')) {
              await m.addColumn(aquariums, aquariums.smartBackend);
            }
            if (!aqNames.contains('sls_base_url')) {
              await m.addColumn(aquariums, aquariums.slsBaseUrl);
            }
            if (!aqNames.contains('sls_token')) {
              await m.addColumn(aquariums, aquariums.slsToken);
            }
            if (!aqNames.contains('sls_temp_dev')) {
              await m.addColumn(aquariums, aquariums.slsTempDev);
            }
            final lightCols =
                await customSelect("PRAGMA table_info('aquarium_lights')")
                    .get();
            final lightNames = lightCols.map((r) => r.data['name']).toSet();
            if (!lightNames.contains('sls_dev')) {
              await m.addColumn(aquariumLights, aquariumLights.slsDev);
            }
          }

          if (from < 22) {
            await m.create(temperatureReadings);
          }

          if (from < 23) {
            final cols =
                await customSelect("PRAGMA table_info('aquarium_lights')")
                    .get();
            final names = cols.map((r) => r.data['name']).toSet();
            if (!names.contains('sls_channel')) {
              await m.addColumn(aquariumLights, aquariumLights.slsChannel);
            }
          }

          if (from < 24) {
            final cols =
                await customSelect("PRAGMA table_info('aquarium_lights')")
                    .get();
            final names = cols.map((r) => r.data['name']).toSet();
            if (!names.contains('schedules')) {
              await m.addColumn(aquariumLights, aquariumLights.schedules);
            }
            // Существующий одиночный интервал — первым диапазоном.
            await customStatement(
              "UPDATE aquarium_lights SET schedules = "
              "'[{\"start\":\"' || start_time || '\",\"end\":\"' || end_time || '\"}]' "
              "WHERE schedules = '[]'",
            );
          }
        },
      );
}