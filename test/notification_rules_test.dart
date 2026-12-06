import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/core/notifications.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/services/notification_service.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<String> makeAquarium({int volume = 250}) => db.createAquarium(
        name: 'Тестовый',
        volume: volume,
        l: 100,
        w: 40,
        h: 50,
        glassThicknessMm: 8,
        airGapCm: 2,
        substrateHeightCm: 5,
        substrateDisplacementFactor: 0.65,
      );

  group('правила напоминаний', () {
    test('умолчания засеяны при создании БД', () async {
      final g = await db.globalRules();
      final water = g.firstWhere((r) => r.target == kWaterChangeType);
      expect(water.intervalDays, kDefaultWaterIntervalDays);
      expect(water.thresholdPercent, kDefaultWaterThresholdPercent);
      final tests =
          g.firstWhere((r) => r.category == NotificationCategory.tests);
      expect(tests.intervalDays, kDefaultTestsIntervalDays);
    });

    test('переопределение интервала наследует остальные умолчания', () async {
      final aid = await makeAquarium();
      await db.saveRule(NotificationRulesCompanion.insert(
        id: 'ov_water',
        aquariumId: Value(aid),
        category: NotificationCategory.maintenance,
        target: kWaterChangeType,
        intervalDays: 10,
        updatedAt: DateTime.now(),
      ));
      final eff = await db.effectiveRules(aid);
      expect(
        eff.firstWhere((r) => r.target == kWaterChangeType).intervalDays,
        10,
      );
      expect(
        eff
            .firstWhere((r) => r.category == NotificationCategory.tests)
            .intervalDays,
        kDefaultTestsIntervalDays,
      );
    });

    test('переопределение может выключить умолчание', () async {
      final aid = await makeAquarium();
      await db.saveRule(NotificationRulesCompanion.insert(
        id: 'ov_water',
        aquariumId: Value(aid),
        category: NotificationCategory.maintenance,
        target: kWaterChangeType,
        intervalDays: 10,
        enabled: const Value(false),
        updatedAt: DateTime.now(),
      ));
      final eff = await db.effectiveRules(aid);
      expect(eff.where((r) => r.target == kWaterChangeType), isEmpty);
    });

    test('добавленное правило аквариума появляется в итоговых', () async {
      final aid = await makeAquarium();
      await db.saveRule(NotificationRulesCompanion.insert(
        id: 'custom_no2',
        aquariumId: Value(aid),
        category: NotificationCategory.tests,
        target: 'some_test_id',
        intervalDays: 7,
        updatedAt: DateTime.now(),
      ));
      final eff = await db.effectiveRules(aid);
      expect(eff.any((r) => r.id == 'custom_no2'), isTrue);
    });

    test('выключенное переопределение видно в UI, но не планируется',
        () async {
      final aid = await makeAquarium();
      await db.saveRule(NotificationRulesCompanion.insert(
        id: 'ov_water',
        aquariumId: Value(aid),
        category: NotificationCategory.maintenance,
        target: kWaterChangeType,
        intervalDays: 5,
        enabled: const Value(false),
        updatedAt: DateTime.now(),
      ));
      // Для UI (includeDisabled) правило остаётся видимым, выключенным.
      final forUi = await db.effectiveRules(aid, includeDisabled: true);
      expect(
        forUi.any((r) => r.target == kWaterChangeType && !r.enabled),
        isTrue,
      );
      // Для планировщика выключенное правило не попадает в расчёт.
      final forSchedule = await db.effectiveRules(aid);
      expect(forSchedule.any((r) => r.target == kWaterChangeType), isFalse);
    });
  });

  group('сервис расчёта дат', () {
    test('подмена и тесты дают верные даты напоминаний', () async {
      SharedPreferences.setMockInitialValues({});
      final aid = await makeAquarium(volume: 250);
      final service = NotificationService(db);
      await service.init();
      await service.setGlobalEnabled(true);

      final changeDate = DateTime(2026, 1, 1);
      await db.saveMaintenance(aid, null, kWaterChangeType, 75, changeDate);

      final testTypeId =
          (await (db.select(db.testTypes)..where((t) => t.deleted.equals(false))).get())
              .first
              .id;
      final testDate = DateTime(2026, 1, 2);
      await db.into(db.waterTests).insert(WaterTestsCompanion.insert(
            id: 't1',
            aquariumId: aid,
            testTypeId: testTypeId,
            value: '5',
            testDate: testDate,
            updatedAt: DateTime.now(),
          ));

      final dues = await service.computeDueReminders();
      final water =
          dues.firstWhere((d) => d.category == NotificationCategory.maintenance);
      expect(water.dueDate, changeDate.add(const Duration(days: 5)));
      expect(water.replacedPercent, closeTo(0, 1e-9));

      final tests = dues.firstWhere(
        (d) =>
            d.category == NotificationCategory.tests &&
            d.target == NotificationTarget.group,
      );
      expect(tests.dueDate, testDate.add(const Duration(days: 14)));

      service.dispose();
    });

    test('глобальный тумблер выключен — напоминаний нет', () async {
      SharedPreferences.setMockInitialValues({});
      final aid = await makeAquarium();
      final service = NotificationService(db);
      await service.init();
      await db.saveMaintenance(aid, null, kWaterChangeType, 75, DateTime(2026, 1, 1));
      expect(await service.computeDueReminders(), isEmpty);
      service.dispose();
    });

    test('тумблер аквариума выключен — его напоминаний нет', () async {
      SharedPreferences.setMockInitialValues({});
      final aid = await makeAquarium();
      final service = NotificationService(db);
      await service.init();
      await service.setGlobalEnabled(true);
      await service.setAquariumEnabled(aid, false);
      await db.saveMaintenance(aid, null, kWaterChangeType, 75, DateTime(2026, 1, 1));
      expect(await service.computeDueReminders(), isEmpty);
      service.dispose();
    });
  });
}