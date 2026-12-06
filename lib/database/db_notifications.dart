// lib/database/db_notifications.dart
part of 'app_database.dart';

extension NotificationRepo on AppDatabase {
  /// Глобальные умолчания при создании/обновлении БД.
  Future<void> seedNotificationDefaults() async {
    final now = DateTime.now();
    await into(notificationRules).insert(
      NotificationRulesCompanion.insert(
        id: 'notif_default_water',
        aquariumId: const Value(null),
        category: NotificationCategory.maintenance,
        target: kWaterChangeType,
        intervalDays: kDefaultWaterIntervalDays,
        thresholdPercent: const Value(kDefaultWaterThresholdPercent),
        enabled: const Value(true),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
    await into(notificationRules).insert(
      NotificationRulesCompanion.insert(
        id: 'notif_default_tests',
        aquariumId: const Value(null),
        category: NotificationCategory.tests,
        target: NotificationTarget.group,
        intervalDays: kDefaultTestsIntervalDays,
        enabled: const Value(true),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Stream<List<NotificationRule>> watchGlobalRules() =>
      (select(notificationRules)
            ..where((t) => t.aquariumId.isNull() & t.deleted.equals(false))
            ..orderBy([(t) => OrderingTerm.asc(t.category)]))
          .watch();

  Stream<List<NotificationRule>> watchAquariumRules(String aquariumId) =>
      (select(notificationRules)
            ..where((t) =>
                t.aquariumId.equals(aquariumId) & t.deleted.equals(false))
            ..orderBy([(t) => OrderingTerm.asc(t.category)]))
          .watch();

  Future<List<NotificationRule>> globalRules() =>
      (select(notificationRules)
            ..where((t) => t.aquariumId.isNull() & t.deleted.equals(false)))
          .get();

  Future<List<NotificationRule>> aquariumRules(String aquariumId) =>
      (select(notificationRules)
            ..where((t) =>
                t.aquariumId.equals(aquariumId) & t.deleted.equals(false)))
          .get();

  Future<void> saveRule(NotificationRulesCompanion rule) =>
      into(notificationRules).insert(rule, mode: InsertMode.insertOrReplace);

  Future<void> softDeleteRule(String id) =>
      (update(notificationRules)..where((t) => t.id.equals(id)))
          .write(NotificationRulesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
      ));

  /// Итоговые правила аквариума: глобальные умолчания, поверх которых
  /// наложены переопределения (совпадение по category+target).
  /// Переопределение может изменить интервал/порог, выключить правило
  /// или добавить новое. Возвращает только включённые.
  Future<List<NotificationRule>> effectiveRules(String aquariumId) async {
    final globals = await globalRules();
    final overrides = await aquariumRules(aquariumId);
    final merged = <String, NotificationRule>{
      for (final g in globals) notificationRuleKey(g.category, g.target): g,
    };
    for (final o in overrides) {
      merged[notificationRuleKey(o.category, o.target)] = o;
    }
    return merged.values.where((r) => r.enabled).toList();
  }
}