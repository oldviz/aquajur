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
  /// или добавить новое. По умолчанию возвращает только включённые
  /// (для планировщика); [includeDisabled] — также выключенные (для UI).
  Future<List<NotificationRule>> effectiveRules(
    String aquariumId, {
    bool includeDisabled = false,
  }) async {
    final globals = await globalRules();
    final overrides = await aquariumRules(aquariumId);
    return _mergeRules(globals, overrides, includeDisabled: includeDisabled);
  }

  /// Реактивная версия [effectiveRules]: пересчитывается при изменении
  /// и умолчаний, и переопределений аквариума.
  Stream<List<NotificationRule>> watchEffectiveRules(
    String aquariumId, {
    bool includeDisabled = false,
  }) {
    late StreamController<List<NotificationRule>> controller;
    StreamSubscription<List<NotificationRule>>? globalSub;
    StreamSubscription<List<NotificationRule>>? overrideSub;
    var globals = <NotificationRule>[];
    var overrides = <NotificationRule>[];

    void emit() {
      if (!controller.isClosed) {
        controller.add(
          _mergeRules(globals, overrides, includeDisabled: includeDisabled),
        );
      }
    }

    controller = StreamController<List<NotificationRule>>(
      onListen: () {
        globalSub = watchGlobalRules().listen((g) {
          globals = g;
          emit();
        });
        overrideSub = watchAquariumRules(aquariumId).listen((o) {
          overrides = o;
          emit();
        });
      },
      onCancel: () {
        globalSub?.cancel();
        overrideSub?.cancel();
      },
    );
    return controller.stream;
  }

  List<NotificationRule> _mergeRules(
    List<NotificationRule> globals,
    List<NotificationRule> overrides, {
    bool includeDisabled = false,
  }) {
    final merged = <String, NotificationRule>{
      for (final g in globals) notificationRuleKey(g.category, g.target): g,
    };
    for (final o in overrides) {
      merged[notificationRuleKey(o.category, o.target)] = o;
    }
    final values = merged.values;
    return includeDisabled
        ? values.toList()
        : values.where((r) => r.enabled).toList();
  }
}