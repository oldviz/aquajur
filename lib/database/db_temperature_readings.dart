part of 'app_database.dart';

/// Архив показаний температуры (SLS-бэкенд).
extension TemperatureReadingsRepo on AppDatabase {
  /// Детерминированный id точки: аквариум + время (UTC, мс).
  /// Одинаковые точки с разных устройств получают один id.
  static String readingId(String aquariumId, DateTime time) =>
      '${aquariumId}_${time.toUtc().millisecondsSinceEpoch}';

  /// Добавляет новые точки; существующие не перезаписывает.
  Future<void> mergeTemperatureReadings(
    String aquariumId,
    Iterable<({DateTime time, double value})> points,
  ) async {
    final now = DateTime.now();
    for (final p in points) {
      await into(temperatureReadings).insert(
        TemperatureReadingsCompanion.insert(
          id: readingId(aquariumId, p.time),
          aquariumId: aquariumId,
          time: p.time,
          value: p.value,
          updatedAt: now,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  Future<List<TemperatureReading>> temperatureReadingsFor(
    String aquariumId, {
    DateTime? since,
    DateTime? until,
  }) {
    var query = select(temperatureReadings)
      ..where((t) =>
          t.aquariumId.equals(aquariumId) & t.deleted.equals(false));
    if (since != null) {
      query = query..where((t) => t.time.isBiggerOrEqualValue(since));
    }
    if (until != null) {
      query = query..where((t) => t.time.isSmallerOrEqualValue(until));
    }
    query = query..orderBy([(t) => OrderingTerm.asc(t.time)]);
    return query.get();
  }
}
