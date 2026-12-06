// lib/core/notifications.dart
/// Категории и цели правил напоминаний (общие для БД, движка и UI).
library;

class NotificationCategory {
  static const String maintenance = 'maintenance';
  static const String tests = 'tests';
  static const String fertilizers = 'fertilizers';
}

class NotificationTarget {
  /// Вся группа событий (любой тест / любое обслуживание).
  static const String group = '*';

  /// Каждый тип отдельно (для тестов): одно правило разворачивается
  /// в расчёт по каждому активному типу теста.
  static const String each = '@each';
}

/// Тип обслуживания «Подмена воды» — для него работает учёт объёма
/// (убывание доли старой воды). Совпадает с Catalog.maintenanceTypes.
const String kWaterChangeType = 'Подмена';

const int kDefaultWaterIntervalDays = 5;
const int kDefaultTestsIntervalDays = 14;
const double kDefaultWaterThresholdPercent = 30.0;

/// Ключ правила для сопоставления умолчания и переопределения.
String notificationRuleKey(String category, String target) =>
    '$category|$target';