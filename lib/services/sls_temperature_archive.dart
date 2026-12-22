// lib/services/sls_temperature_archive.dart
import '../database/app_database.dart';
import 'sls_service.dart';

/// Архив температуры SLS-бэкенда: шлюз пишет кольцевой CSV-буфер
/// (Lua-логгер каждые 30 минут), приложение забирает его в свою
/// синхронизируемую БД — глубина истории не ограничена флеш шлюза.
class SlsTemperatureArchive {
  /// Разбирает CSV логгера: «unix-секунды,температура» построчно.
  /// Битые строки пропускаются.
  static List<({DateTime time, double value})> parseCsv(String csv) {
    final points = <({DateTime time, double value})>[];
    for (final line in csv.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final comma = trimmed.indexOf(',');
      if (comma <= 0) continue;
      final unix = int.tryParse(trimmed.substring(0, comma).trim());
      final value = double.tryParse(
          trimmed.substring(comma + 1).trim().replaceAll(',', '.'));
      if (unix == null || value == null) continue;
      points.add((
        time: DateTime.fromMillisecondsSinceEpoch(unix * 1000, isUtc: true)
            .toLocal(),
        value: value,
      ));
    }
    points.sort((a, b) => a.time.compareTo(b.time));
    return points;
  }

  /// Забирает буфер шлюза в архив приложения. Ошибки сети наружу
  /// не пробрасывает молча — вызывающий решает, показывать ли их.
  static Future<int> syncFromGateway(
    AppDatabase db,
    Aquarium aquarium,
    String baseUrl,
    String token,
  ) async {
    final csv =
        await SlsService.readLoggerCsv(baseUrl, token, aquarium.id);
    if (csv == null || csv.isEmpty) return 0;
    final points = parseCsv(csv);
    await db.mergeTemperatureReadings(aquarium.id, points);
    return points.length;
  }
}
