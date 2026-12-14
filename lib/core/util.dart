import 'dart:math';

final _rng = Random.secure();

/// UUID v4 без внешних зависимостей — первичный ключ для всех записей.
String newId() {
  final b = List<int>.generate(16, (_) => _rng.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}'
      '-${h.substring(16, 20)}-${h.substring(20)}';
}

int _min(String hhmm) {
  final p = hhmm.split(':');
  return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
}

/// Длительность свечения в часах, с корректным переходом через полночь.
double lightHours(String start, String end) {
  final d = (_min(end) - _min(start) + 1440) % 1440;
  return (d == 0 ? 1440 : d) / 60.0;
}

String fmtHours(double h) {
  final s = h.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

String fmtNum(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Нулевой результат теста хранится и показывается как «0»
/// (ввод «0», «0.0», «.0», «0,00» и т.п.). Остальные значения не меняем.
String normalizeTestValue(String raw) {
  final v = double.tryParse(raw.trim().replaceAll(',', '.'));
  return v == 0 ? '0' : raw;
}

/// Рассчитывает реальный объем воды в литрах (Нетто), учитывая стекло, воздушный зазор и грунт.
double calculateNetVolume({
  required double lengthCm,
  required double widthCm,
  required double heightCm,
  required double glassThicknessMm,
  required double airGapCm,
  required double substrateHeightCm,
  required double substrateDisplacementFactor,
}) {
  // Переводим толщину стекла из мм в см
  final t = glassThicknessMm / 10.0;
  
  // Внутренние длина и ширина (минус стекло с двух сторон)
  final innerL = lengthCm - (2 * t);
  final innerW = widthCm - (2 * t);
  
  // Высота столба воды от внутреннего дна до поверхности
  final waterH = heightCm - t - airGapCm;

  if (innerL <= 0 || innerW <= 0 || waterH <= 0) {
    return 0.0;
  }

  final innerArea = innerL * innerW; // Площадь основания в кв. см
  
  // Эффективная высота воды с учетом вытеснения грунтом.
  // Грунт занимает объем, эквивалентный его высоте, умноженной на коэффициент плотности (вытеснения).
  // Например, если грунт 5 см и фактор 0.65 (пропант), он "съедает" 3.25 см высоты воды.
  final effectiveSoilHeight = substrateHeightCm * substrateDisplacementFactor;
  
  // Реальная глубина чистой воды
  final netWaterDepth = waterH - effectiveSoilHeight;

  if (netWaterDepth <= 0) {
    return 0.0;
  }

  // Объем в кубических сантиметрах -> Литры (/1000)
  final volumeLiters = (innerArea * netWaterDepth) / 1000.0;
  
  // Округляем до целого числа, так как поле volume в БД Integer
  return volumeLiters.roundToDouble();
}