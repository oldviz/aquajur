// lib/services/uhe_engine.dart
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'uhe_instructions.dart';

class UheTestConfig {
  final String name;

  /// Таблица для IPS: [Index, H, S, V, RawResult].
  /// Пустая таблица = тест титрованием, цветовой шкалы нет.
  final List<List<int>> points;

  /// Таблица для AMOLED/OLED. null = в оригинале совпадает с IPS.
  final List<List<int>>? pointsAmoled;

  final double divisor;
  final int waitTimeSeconds;

  /// Текст инструкции. Сами тексты живут в uhe_instructions.dart.
  final String instruction;

  /// Единица измерения результата.
  final String unit;

  /// true = тест на мутность (прозрачность чёрного креста), а не на цвет.
  final bool turbidity;

  /// true = геометрическая интерполяция таблицы (как в UHE для калия).
  final bool geometric;

  const UheTestConfig({
    required this.name,
    required this.points,
    this.pointsAmoled,
    required this.divisor,
    required this.waitTimeSeconds,
    required this.instruction,
    this.unit = 'мг/л',
    this.turbidity = false,
    this.geometric = false,
  });

  bool get hasAmoledVariant => pointsAmoled != null;

  /// Тест выполняется титрованием, а не сравнением цвета.
  bool get isTitration => points.isEmpty;

  List<List<int>> tableFor({bool amoled = false}) {
    if (amoled && pointsAmoled != null) return pointsAmoled!;
    return points;
  }
}

class UheEngine {
  /// Псевдонимы кодов из справочника -> ключ движка.
  /// Ключи нормализованы: верхний регистр, без пробелов, тире — дефис.
  static const Map<String, String> _codeAliases = {
    'PH': 'PH5',
    'PH5-9': 'PH5',
    'PH59': 'PH5',
    'PH5.0-9.0': 'PH5',
    'ПО': 'PO',
    'MNO': 'PO',
    'SI': 'SIO3',
  };

  static String _normalizeCode(String code) {
    var s = code.toUpperCase().trim();
    s = s
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('−', '-');
    s = s.replaceAll(' ', '');
    return s;
  }

  static final Map<String, UheTestConfig> configs = {
    // ============================================================
    // Титрование
    // ============================================================
    'GH': const UheTestConfig(
      name: 'Общая жёсткость (GH)',
      divisor: 1.0,
      waitTimeSeconds: 0,
      unit: 'dGH',
      instruction: UheInstructions.gh,
      points: [],
    ),

    'KH': const UheTestConfig(
      name: 'Карбонатная жёсткость (KH)',
      divisor: 1.0,
      waitTimeSeconds: 0,
      unit: 'dKH',
      instruction: UheInstructions.kh,
      points: [],
    ),

    'CA': const UheTestConfig(
      name: 'Кальций (Ca)',
      divisor: 1.0,
      waitTimeSeconds: 0,
      unit: 'мг/л',
      instruction: UheInstructions.ca,
      points: [],
    ),

    'MG': const UheTestConfig(
      name: 'Магний (Mg)',
      divisor: 1.0,
      waitTimeSeconds: 0,
      unit: 'мг/л',
      instruction: UheInstructions.mg,
      points: [],
    ),

    // ============================================================
    // Цветовые тесты
    // ============================================================
    'NO3': const UheTestConfig(
      name: 'Нитраты (NO3)',
      divisor: 1.0,
      waitTimeSeconds: 600,
      instruction: UheInstructions.no3,
      points: [
        [0, 87, 1, 100, 1],
        [12, 87, 10, 100, 4],
        [25, 87, 15, 100, 10],
        [37, 87, 34, 100, 20],
        [50, 87, 40, 100, 40],
        [60, 87, 49, 100, 50],
        [80, 87, 60, 100, 100],
        [100, 87, 80, 100, 150],
      ],
      pointsAmoled: [
        [0, 86, 1, 100, 1],
        [12, 86, 10, 100, 4],
        [25, 86, 15, 100, 10],
        [37, 86, 34, 100, 20],
        [50, 86, 40, 100, 40],
        [60, 86, 49, 100, 50],
        [80, 86, 60, 100, 100],
        [100, 86, 80, 100, 150],
      ],
    ),

    'NO2': const UheTestConfig(
      name: 'Нитриты (NO2)',
      divisor: 100.0,
      waitTimeSeconds: 600,
      instruction: UheInstructions.no2,
      points: [
        [0, 87, 1, 100, 1],
        [12, 87, 10, 100, 4],
        [25, 87, 15, 100, 10],
        [37, 87, 34, 100, 20],
        [50, 87, 40, 100, 40],
        [60, 87, 49, 100, 50],
        [80, 87, 60, 100, 100],
        [100, 87, 80, 100, 150],
      ],
      pointsAmoled: [
        [0, 86, 1, 100, 1],
        [12, 86, 10, 100, 4],
        [25, 86, 15, 100, 10],
        [37, 86, 34, 100, 20],
        [50, 86, 40, 100, 40],
        [60, 86, 49, 100, 50],
        [80, 86, 60, 100, 100],
        [100, 86, 80, 100, 150],
      ],
    ),

    'PO4': const UheTestConfig(
      name: 'Фосфаты (PO4)',
      divisor: 100.0,
      waitTimeSeconds: 300,
      instruction: UheInstructions.po4,
      points: [
        [0, 57, 2, 100, 1],
        [17, 57, 12, 100, 10],
        [33, 57, 16, 92, 20],
        [50, 57, 32, 84, 50],
        [67, 57, 49, 84, 100],
        [83, 57, 80, 82, 200],
        [100, 57, 86, 76, 400],
      ],
      pointsAmoled: [
        [0, 55, 2, 100, 1],
        [17, 55, 7, 95, 10],
        [33, 55, 13, 90, 20],
        [50, 55, 30, 90, 50],
        [67, 55, 45, 87, 100],
        [83, 55, 77, 82, 200],
        [100, 55, 85, 77, 400],
      ],
    ),

    'FE': const UheTestConfig(
      name: 'Железо (Fe)',
      divisor: 100.0,
      waitTimeSeconds: 300,
      instruction: UheInstructions.fe,
      points: [
        [0, 6, 1, 100, 1],
        [17, 6, 7, 100, 10],
        [33, 6, 14, 100, 20],
        [50, 6, 27, 100, 50],
        [67, 6, 49, 100, 100],
        [83, 6, 67, 100, 200],
        [100, 6, 76, 100, 300],
      ],
      pointsAmoled: [
        [0, 4, 1, 100, 1],
        [17, 4, 7, 100, 10],
        [33, 4, 12, 100, 20],
        [50, 4, 27, 100, 50],
        [67, 4, 47, 100, 100],
        [83, 4, 73, 100, 200],
        [100, 4, 86, 100, 300],
      ],
    ),

    'NH': const UheTestConfig(
      name: 'Аммоний (NH)',
      divisor: 100.0,
      waitTimeSeconds: 900,
      instruction: UheInstructions.nh,
      points: [
        [0, 27, 4, 100, 1],
        [25, 34, 13, 100, 3],
        [50, 49, 20, 90, 10],
        [75, 54, 46, 85, 30],
        [100, 54, 68, 76, 100],
      ],
    ),

    'CL': const UheTestConfig(
      name: 'Хлориды (Cl)',
      divisor: 100.0,
      waitTimeSeconds: 180,
      instruction: UheInstructions.cl,
      points: [
        [0, 18, 0, 100, 1],
        [25, 18, 28, 100, 10],
        [50, 18, 68, 100, 36],
        [75, 16, 100, 91, 100],
        [100, 8, 100, 84, 380],
      ],
    ),

    'CU': const UheTestConfig(
      name: 'Медь (Cu)',
      divisor: 100.0,
      waitTimeSeconds: 300,
      instruction: UheInstructions.cu,
      points: [
        [0, 62, 4, 97, 1],
        [25, 62, 21, 97, 16],
        [50, 62, 51, 95, 54],
        [75, 62, 68, 94, 134],
        [100, 62, 86, 90, 380],
      ],
    ),

    'SIO3': const UheTestConfig(
      name: 'Силикаты (SiO3)',
      divisor: 100.0,
      waitTimeSeconds: 300,
      instruction: UheInstructions.sio3,
      points: [
        [0, 56, 2, 100, 1],
        [25, 56, 15, 100, 30],
        [50, 56, 24, 90, 150],
        [75, 56, 68, 75, 530],
        [100, 60, 100, 64, 1000],
      ],
    ),

    // === КАЛИЙ: МУТНОСТЬ, геометрическая интерполяция ===
    'K': const UheTestConfig(
      name: 'Калий (K)',
      divisor: 10.0,
      waitTimeSeconds: 120,
      turbidity: true,
      geometric: true,
      instruction: UheInstructions.k,
      points: [
        [0, 100, 100, 100, 10],
        [25, 100, 75, 100, 30],
        [50, 100, 50, 100, 50],
        [75, 100, 30, 100, 100],
        [100, 100, 5, 100, 250],
      ],
    ),

    'MN': const UheTestConfig(
      name: 'Марганец (Mn)',
      divisor: 1000.0,
      waitTimeSeconds: 600,
      instruction: UheInstructions.mn,
      points: [
        [0, 6, 1, 100, 10],
        [16, 6, 10, 100, 100],
        [33, 6, 13, 92, 200],
        [50, 6, 22, 80, 500],
        [66, 6, 36, 74, 1000],
        [83, 6, 75, 66, 2000],
        [100, 6, 100, 44, 4000],
      ],
    ),

    // === pH: универсальный 5–9 (tablePH5 в оригинале) ===
    'PH5': const UheTestConfig(
      name: 'pH 5-9',
      divisor: 10.0,
      waitTimeSeconds: 0,
      unit: 'pH',
      instruction: UheInstructions.ph5,
      points: [
        [0, 9, 82, 100, 50],
        [12, 11, 45, 100, 55],
        [25, 14, 34, 100, 60],
        [37, 16, 30, 100, 65],
        [50, 18, 25, 100, 70],
        [62, 25, 25, 94, 75],
        [75, 26, 20, 94, 80],
        [87, 33, 18, 94, 85],
        [100, 39, 6, 94, 90],
      ],
      pointsAmoled: [
        [0, 9, 82, 100, 50],
        [12, 11, 45, 100, 55],
        [25, 14, 34, 100, 60],
        [37, 16, 30, 100, 65],
        [50, 18, 23, 100, 70],
        [62, 23, 19, 95, 75],
        [75, 27, 15, 95, 80],
        [87, 35, 15, 95, 85],
        [100, 41, 7, 89, 90],
      ],
    ),

    'PH6': const UheTestConfig(
      name: 'pH 6.0–8.0',
      divisor: 10.0,
      waitTimeSeconds: 0,
      unit: 'pH',
      instruction: UheInstructions.ph6,
      points: [
        [0, 19, 31, 95, 60],
        [10, 23, 26, 96, 62],
        [20, 25, 26, 95, 64],
        [30, 32, 22, 94, 66],
        [50, 41, 24, 89, 70],
        [60, 48, 34, 86, 72],
        [70, 52, 51, 85, 74],
        [80, 55, 52, 85, 76],
        [90, 56, 61, 94, 78],
        [100, 56, 69, 95, 80],
      ],
      pointsAmoled: [
        [0, 17, 21, 100, 60],
        [10, 21, 20, 97, 62],
        [20, 25, 20, 96, 64],
        [30, 33, 15, 96, 66],
        [50, 41, 21, 90, 70],
        [60, 47, 21, 90, 72],
        [70, 51, 40, 85, 74],
        [80, 54, 37, 82, 76],
        [90, 54, 49, 92, 78],
        [100, 54, 52, 90, 80],
      ],
    ),

    'PH7': const UheTestConfig(
      name: 'pH 7.6–8.6',
      divisor: 10.0,
      waitTimeSeconds: 0,
      unit: 'pH',
      instruction: UheInstructions.ph7,
      points: [
        [0, 111, 108, 100, 76],
        [20, 115, 22, 92, 78],
        [40, 105, 20, 85, 80],
        [60, 94, 13, 85, 82],
        [80, 87, 16, 77, 84],
        [100, 80, 15, 66, 86],
      ],
    ),

    'PH8': const UheTestConfig(
      name: 'pH 7.4–9.2',
      divisor: 10.0,
      waitTimeSeconds: 0,
      unit: 'pH',
      instruction: UheInstructions.ph8,
      points: [
        [0, 14, 42, 100, 74],
        [11, 15, 39, 100, 76],
        [22, 16, 36, 89, 78],
        [33, 17, 36, 89, 80],
        [44, 19, 27, 82, 82],
        [55, 23, 17, 80, 84],
        [66, 41, 10, 75, 86],
        [77, 54, 16, 75, 88],
        [88, 57, 30, 77, 90],
        [100, 60, 34, 85, 92],
      ],
    ),

    // === FeCh: таблица как у Fe (как в оригинале), таймер 1 час ===
    'FECH': const UheTestConfig(
      name: 'Хелатное железо (FeCh)',
      divisor: 100.0,
      waitTimeSeconds: 3600,
      instruction: UheInstructions.feCh,
      points: [
        [0, 6, 1, 100, 1],
        [17, 6, 7, 100, 10],
        [33, 6, 14, 100, 20],
        [50, 6, 27, 100, 50],
        [67, 6, 49, 100, 100],
        [83, 6, 67, 100, 200],
        [100, 6, 76, 100, 300],
      ],
      pointsAmoled: [
        [0, 4, 1, 100, 1],
        [17, 4, 7, 100, 10],
        [33, 4, 12, 100, 20],
        [50, 4, 27, 100, 50],
        [67, 4, 47, 100, 100],
        [83, 4, 73, 100, 200],
        [100, 4, 86, 100, 300],
      ],
    ),

    // === ПО = MnO в оригинале UHE ===
    'PO': const UheTestConfig(
      name: 'Перманентная окисляемость (ПО)',
      divisor: 100.0,
      waitTimeSeconds: 1200,
      unit: 'мг/л (O₂)',
      instruction: UheInstructions.po,
      points: [
        [0, 85, 89, 92, 1],
        [50, 93, 63, 98, 500],
        [100, 100, 50, 73, 1000],
      ],
    ),
  };

  /// Определяет ключ движка по названию типа из справочника.
  static String? resolveKey(String catalogName) {
    final raw = catalogName.trim();
    if (raw.isEmpty) return null;

    final colon = raw.indexOf(':');
    final codeRaw = (colon > 0 ? raw.substring(0, colon) : raw).trim();
    final code = _normalizeCode(codeRaw);
    final aliased = _codeAliases[code] ?? code;
    if (configs.containsKey(aliased)) return aliased;

    // Fallback для нестандартных названий: сначала более длинные ключи,
    // чтобы FECH не перехватывался FE, а KH не перехватывался K.
    final upper = raw.toUpperCase();
    final keys = configs.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      if (upper.contains(k)) return k;
    }
    return null;
  }

  static UheTestConfig? getConfigByCatalogName(String catalogName) {
    final key = resolveKey(catalogName);
    return key == null ? null : configs[key];
  }

  /// Линейная интерполяция таблицы до 101 элемента.
  static List<List<double>> interpolateTable(List<List<int>> rawPoints) {
    if (rawPoints.isEmpty) return [];
    final sorted = List<List<int>>.from(rawPoints)
      ..sort((a, b) => a[0].compareTo(b[0]));
    final result = List.generate(101, (_) => List.filled(5, 0.0));
    int idx = 0;

    for (int i = 0; i < sorted.length - 1; i++) {
      final p1 = sorted[i];
      final p2 = sorted[i + 1];
      final steps = p2[0] - p1[0];
      if (steps <= 0) continue;
      for (int s = 0; s < steps && idx < 101; s++) {
        final t = s / steps;
        result[idx][0] = idx.toDouble();
        for (int c = 1; c < 5; c++) {
          result[idx][c] = p1[c] + (p2[c] - p1[c]) * t;
        }
        idx++;
      }
    }

    while (idx < 101) {
      final last = sorted.last;
      result[idx][0] = idx.toDouble();
      for (int c = 1; c < 5; c++) {
        result[idx][c] = last[c].toDouble();
      }
      idx++;
    }
    return result;
  }

  /// Геометрическая интерполяция (как setCurrentTableGeometr в UHE).
  static List<List<double>> interpolateTableGeometric(
      List<List<int>> rawPoints) {
    if (rawPoints.isEmpty) return [];
    final sorted = List<List<int>>.from(rawPoints)
      ..sort((a, b) => a[0].compareTo(b[0]));
    final result = List.generate(101, (_) => List.filled(5, 0.0));
    int idx = 0;

    for (int i = 0; i < sorted.length - 1; i++) {
      final p1 = sorted[i];
      final p2 = sorted[i + 1];
      final steps = p2[0] - p1[0];
      if (steps <= 0) continue;
      final denom = steps > 1 ? steps - 1 : 1;

      final ratios = List<double>.filled(5, -1);
      for (int c = 1; c < 5; c++) {
        final a = p1[c].toDouble();
        final b = p2[c].toDouble();
        if (a > 0 && b > 0) {
          ratios[c] = math.pow(b / a, 1.0 / denom).toDouble();
        }
      }

      for (int s = 0; s < steps && idx < 101; s++) {
        result[idx][0] = idx.toDouble();
        for (int c = 1; c < 5; c++) {
          final a = p1[c].toDouble();
          final b = p2[c].toDouble();
          if (ratios[c] < 0) {
            result[idx][c] = a + (b - a) * (s / steps);
          } else {
            result[idx][c] = a * math.pow(ratios[c], s);
          }
        }
        idx++;
      }
    }

    while (idx < 101) {
      final last = sorted.last;
      result[idx][0] = idx.toDouble();
      for (int c = 1; c < 5; c++) {
        result[idx][c] = last[c].toDouble();
      }
      idx++;
    }
    return result;
  }

  /// Таблицы константные, поэтому интерполяция кешируется:
  /// getResult вызывается на каждое движение ползунка, а пересчёт
  /// 101 строки (с pow для геометрической таблицы) на каждом кадре
  /// даёт заметные подлагивания при перетаскивании.
  static final Map<String, List<List<double>>> _interpolatedCache = {};

  static List<List<double>> _interpolatedFor(
    String testKey,
    UheTestConfig config, {
    required bool amoled,
  }) {
    final cacheKey = '$testKey:${amoled ? 'amoled' : 'ips'}';
    return _interpolatedCache.putIfAbsent(cacheKey, () {
      final table = config.tableFor(amoled: amoled);
      return config.geometric
          ? interpolateTableGeometric(table)
          : interpolateTable(table);
    });
  }

  /// Цвет / мутность и результат для позиции ползунка (0-100).
  static ({Color color, double value, double opacity}) getResult(
    String testKey,
    int sliderPos, {
    bool amoled = false,
  }) {
    final config = configs[testKey];
    if (config == null) {
      return (color: Colors.grey, value: 0.0, opacity: 1.0);
    }

    final interpolated = _interpolatedFor(testKey, config, amoled: amoled);
    if (interpolated.isEmpty) {
      return (color: Colors.grey, value: 0.0, opacity: 1.0);
    }

    final pos = sliderPos.clamp(0, 100);
    final row = interpolated[pos];
    final finalValue = row[4] / config.divisor;

    if (config.turbidity) {
      final opacity = (row[2] / 100.0).clamp(0.0, 1.0);
      return (color: Colors.white, value: finalValue, opacity: opacity);
    }

    return (
      color: _hsvToColor(row[1], row[2], row[3]),
      value: finalValue,
      opacity: 1.0,
    );
  }

  /// HSV -> Color по правилам UHE: H заворачивается через 1.0
  /// (в таблице pH7 есть 111 и 115), S и V ограничены 0.999.
  static Color _hsvToColor(double h, double s, double v) {
    var hh = h / 100.0;
    while (hh >= 1.0) {
      hh -= 1.0;
    }
    if (hh < 0) hh += 1.0;

    var ss = s / 100.0;
    if (ss >= 1.0) ss = 0.999;
    if (ss < 0) ss = 0.0;

    var vv = v / 100.0;
    if (vv >= 1.0) vv = 0.999;
    if (vv < 0) vv = 0.0;

    return HSVColor.fromAHSV(1.0, hh * 360.0, ss, vv).toColor();
  }
}