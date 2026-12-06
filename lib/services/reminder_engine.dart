// lib/services/reminder_engine.dart
/// Чистая математика напоминаний (без БД и Flutter) — удобно тестировать.
library;

/// Подмена воды: дата и объём.
class WaterChangeEvent {
  final DateTime date;
  final double volume;
  const WaterChangeEvent(this.date, this.volume);
}

/// Состояние воды после серии подмен.
class WaterChangeState {
  /// Дата последней «полноценной» подмены (заменено ≥ порога), сбросившей
  /// таймер. null — полноценных подмен не было.
  final DateTime? lastReset;

  /// Доля оставшейся «старой» воды относительно момента последнего сброса
  /// (1.0 = сразу после сброса). Заменено = (1 − oldFraction).
  final double oldFraction;

  const WaterChangeState(this.lastReset, this.oldFraction);

  double get replacedPercent => (1 - oldFraction) * 100;
}

/// Убывание доли старой воды: каждая подмена объёма v в аквариуме V
/// умножает долю на (1 − v/V). Последовательные мелкие подмены НЕ
/// складываются линейно (вторая удаляет уже смесь старой и новой воды).
/// Таймер сбрасывается, когда заменено ≥ thresholdPercent (доля ≤ 1−порог);
/// после сброса отсчёт доли начинается заново с 1.0.
WaterChangeState computeWaterChangeState(
  List<WaterChangeEvent> changes,
  double tankVolume,
  double thresholdPercent,
) {
  final sorted = [...changes]..sort((a, b) => a.date.compareTo(b.date));
  final resetBelow = 1.0 - thresholdPercent / 100.0;
  var oldFraction = 1.0;
  DateTime? lastReset;

  for (final c in sorted) {
    if (tankVolume <= 0) break;
    var frac = c.volume / tankVolume;
    if (frac < 0) frac = 0;
    if (frac > 1) frac = 1;
    oldFraction *= (1 - frac);
    if (oldFraction <= resetBelow + 1e-9) {
      lastReset = c.date;
      oldFraction = 1.0;
    }
  }
  return WaterChangeState(lastReset, oldFraction);
}

/// Дата напоминания: последнее действие (или базовая дата, если действий
/// не было) плюс интервал N дней.
DateTime reminderDue(DateTime? lastAction, DateTime baseline, int intervalDays) =>
    (lastAction ?? baseline).add(Duration(days: intervalDays));

/// Ближайшее срабатывание в заданное время суток. Если срок ещё не наступил —
/// в день срока (далее ежедневный повтор). Если просрочен — сегодня в это
/// время, а если оно уже прошло — завтра.
DateTime nextReminderOccurrence(
    DateTime due, int hour, int minute, DateTime now) {
  var target = DateTime(due.year, due.month, due.day, hour, minute);
  if (!target.isAfter(now)) {
    target = DateTime(now.year, now.month, now.day, hour, minute);
    if (!target.isAfter(now)) target = target.add(const Duration(days: 1));
  }
  return target;
}

/// Результат расчёта напоминания для аквариума.
class ReminderDue {
  final String aquariumId;
  final String aquariumName;
  final String ruleId;
  final String category;
  final String target;

  /// Человекочитаемая подпись («Подмена воды», «Тесты», «NO2: Нитриты»).
  final String label;
  final DateTime dueDate;
  final bool overdue;

  /// Для подмены — процент заменённой воды с последнего сброса.
  final double? replacedPercent;

  const ReminderDue({
    required this.aquariumId,
    required this.aquariumName,
    required this.ruleId,
    required this.category,
    required this.target,
    required this.label,
    required this.dueDate,
    required this.overdue,
    this.replacedPercent,
  });
}