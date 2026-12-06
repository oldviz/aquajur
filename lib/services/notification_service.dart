// lib/services/notification_service.dart
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/notifications.dart';
import '../database/app_database.dart';
import 'reminder_engine.dart';

/// Настройки и расчёт напоминаний. Сами уведомления (планирование,
/// повтор, группировка) подключаются на следующем этапе; здесь —
/// хранение настроек и вычисление дат срабатывания.
class NotificationService extends ChangeNotifier {
  final AppDatabase db;

  NotificationService(this.db);

  static const _kGlobalEnabled = 'notif_global_enabled';
  static const _kHour = 'notif_hour';
  static const _kMinute = 'notif_minute';
  static String _kAquarium(String id) => 'notif_aq_$id';

  SharedPreferences? _prefs;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  bool get globalEnabled => _prefs?.getBool(_kGlobalEnabled) ?? false;
  int get hour => _prefs?.getInt(_kHour) ?? 10;
  int get minute => _prefs?.getInt(_kMinute) ?? 0;

  bool aquariumEnabled(String id) => _prefs?.getBool(_kAquarium(id)) ?? true;

  Future<void> setGlobalEnabled(bool v) async {
    await _prefs?.setBool(_kGlobalEnabled, v);
    notifyListeners();
  }

  Future<void> setTime(int h, int m) async {
    await _prefs?.setInt(_kHour, h);
    await _prefs?.setInt(_kMinute, m);
    notifyListeners();
  }

  Future<void> setAquariumEnabled(String id, bool v) async {
    await _prefs?.setBool(_kAquarium(id), v);
    notifyListeners();
  }

  /// Вычисляет даты напоминаний по всем аквариумам с учётом
  /// глобального тумблера, тумблеров аквариумов и итоговых правил.
  Future<List<ReminderDue>> computeDueReminders() async {
    if (!globalEnabled) return [];
    final now = DateTime.now();
    final result = <ReminderDue>[];

    final aquariums = await (db.select(db.aquariums)
          ..where((t) => t.deleted.equals(false)))
        .get();
    final testTypes = await (db.select(db.testTypes)
          ..where((t) => t.deleted.equals(false)))
        .get();
    final testTypeNames = {for (final t in testTypes) t.id: t.name};

    for (final aq in aquariums) {
      if (!aquariumEnabled(aq.id)) continue;
      final rules = await db.effectiveRules(aq.id);
      final baseline = aq.launchDate ?? aq.createdAt;
      final volume = aq.volume.toDouble();

      for (final rule in rules) {
        result.addAll(
          await _remindersForRule(aq, rule, baseline, volume, testTypeNames, now),
        );
      }
    }

    result.sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return result;
  }

  Future<List<ReminderDue>> _remindersForRule(
    Aquarium aq,
    NotificationRule rule,
    DateTime baseline,
    double volume,
    Map<String, String> testTypeNames,
    DateTime now,
  ) async {
    ReminderDue make(String label, DateTime? last, {double? replaced}) {
      final due = reminderDue(last, baseline, rule.intervalDays);
      return ReminderDue(
        aquariumId: aq.id,
        aquariumName: aq.name,
        ruleId: rule.id,
        category: rule.category,
        target: rule.target,
        label: label,
        dueDate: due,
        overdue: !now.isBefore(due),
        replacedPercent: replaced,
      );
    }

    switch (rule.category) {
      case NotificationCategory.maintenance:
        final records = await (db.select(db.maintenanceRecords)
              ..where((t) =>
                  t.aquariumId.equals(aq.id) & t.deleted.equals(false)))
            .get();

        if (rule.target == NotificationTarget.group) {
          final last = _maxDate(records.map((r) => r.actionDate));
          return [make('Обслуживание', last)];
        }

        final typed =
            records.where((r) => r.maintenanceType == rule.target).toList();

        if (rule.target == kWaterChangeType) {
          final state = computeWaterChangeState(
            typed.map((r) => WaterChangeEvent(r.actionDate, r.volumeOrAmount)).toList(),
            volume,
            rule.thresholdPercent,
          );
          return [make(rule.target, state.lastReset,
              replaced: state.replacedPercent)];
        }

        return [make(rule.target, _maxDate(typed.map((r) => r.actionDate)))];

      case NotificationCategory.tests:
        final tests = await (db.select(db.waterTests)
              ..where((t) =>
                  t.aquariumId.equals(aq.id) & t.deleted.equals(false)))
            .get();

        if (rule.target == NotificationTarget.each) {
          return [
            for (final type in testTypeNames.entries)
              make(
                type.value,
                _maxDate(tests
                    .where((t) => t.testTypeId == type.key)
                    .map((t) => t.testDate)),
              ),
          ];
        }

        if (rule.target == NotificationTarget.group) {
          return [make('Тесты', _maxDate(tests.map((t) => t.testDate)))];
        }

        final last = _maxDate(tests
            .where((t) => t.testTypeId == rule.target)
            .map((t) => t.testDate));
        return [make(testTypeNames[rule.target] ?? 'Тест', last)];

      case NotificationCategory.fertilizers:
        final apps = await (db.select(db.fertilizerApplications)
              ..where((t) =>
                  t.aquariumId.equals(aq.id) & t.deleted.equals(false)))
            .get();
        if (rule.target == NotificationTarget.group) {
          return [make('Удобрения', _maxDate(apps.map((a) => a.actionDate)))];
        }
        final last = _maxDate(apps
            .where((a) => a.fertilizerTypeId == rule.target)
            .map((a) => a.actionDate));
        return [make('Удобрение', last)];

      default:
        return [];
    }
  }

  DateTime? _maxDate(Iterable<DateTime> dates) {
    DateTime? max;
    for (final d in dates) {
      if (max == null || d.isAfter(max)) max = d;
    }
    return max;
  }
}