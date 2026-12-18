import 'package:material_ui/material_ui.dart';

class DefaultType {
  final String id;
  final String name;
  const DefaultType({
    required this.id,
    required this.name,
  });
}

abstract final class Catalog {
  static const defaultTestTypes = <DefaultType>[
    DefaultType(id: 'def_test_nh', name: 'NH: Аммиак / Аммоний'),
    DefaultType(id: 'def_test_no2', name: 'NO2: Нитриты'),
    DefaultType(id: 'def_test_no3', name: 'NO3: Нитраты'),
    DefaultType(id: 'def_test_po4', name: 'PO4: Фосфаты'),
    DefaultType(id: 'def_test_gh', name: 'GH: Общая жёсткость'),
    DefaultType(id: 'def_test_kh', name: 'KH: Карбонатная жёсткость'),

    // Один тест pH. Диапазон (5.0-9.0 / 6.0-8.0 / 7.6-8.6 / 7.4-9.2)
    // выбирается переключателем внутри самого теста.
    DefaultType(id: 'def_test_ph', name: 'pH: Кислотность'),

    DefaultType(id: 'def_test_tds', name: 'TDS: Растворённые вещества'),
    // === ПРОЧИЕ ТЕСТЫ ===
    DefaultType(id: 'def_test_ca', name: 'Ca: Кальций'),
    DefaultType(id: 'def_test_mg', name: 'Mg: Магний'),
    DefaultType(id: 'def_test_fe', name: 'Fe: Железо'),
    DefaultType(id: 'def_test_fech', name: 'FeCh: Хелатное железо'),
    DefaultType(id: 'def_test_cl', name: 'Cl: Свободный хлор'),
    DefaultType(id: 'def_test_cu', name: 'Cu: Медь'),
    DefaultType(id: 'def_test_k', name: 'K: Калий'),
    DefaultType(id: 'def_test_mn', name: 'Mn: Марганец'),
    DefaultType(id: 'def_test_po', name: 'ПО: Перманентная окисляемость'),
  ];

  static const defaultFertilizerTypes = <DefaultType>[
    DefaultType(id: 'def_fert_npk', name: 'NPK: Макро'),
    DefaultType(id: 'def_fert_micro', name: 'MICRO: Микроэлементы'),
    DefaultType(id: 'def_fert_fe', name: 'Fe: Железо'),
    DefaultType(id: 'def_fert_k', name: 'K: Калий'),
    DefaultType(id: 'def_fert_c', name: 'C: Углерод'),
  ];

  static const maintenanceTypes = <String>[
    'Подмена',
    'Сифонка грунта',
    'Обслуживание фильтра',
  ];

  static const hydrobiontTypes = <String>[
    'Рыбы',
    'Растения',
    'Ракообразные',
    'Моллюски',
  ];

  /// Типы запасов (вкладка «Запасы» на экране «База знаний»).
  static const supplyTypes = <String>[
    'Корма',
    'Тесты',
    'Лекарства',
    'Удобрения',
    'Другое',
  ];

  static IconData supplyIcon(String type) {
    switch (type) {
      case 'Корма':
        return Icons.set_meal_outlined;
      case 'Тесты':
        return Icons.science_outlined;
      case 'Лекарства':
        return Icons.medication_outlined;
      case 'Удобрения':
        return Icons.eco_outlined;
      default:
        return Icons.category_outlined;
    }
  }

  /// Цвет типа запасов для фильтров и индикаторов.
  static Color supplyTypeColor(String type) {
    switch (type) {
      case 'Корма':
        return Colors.orange;
      case 'Тесты':
        return Colors.blue;
      case 'Лекарства':
        return Colors.red;
      case 'Удобрения':
        return Colors.green;
      default:
        return Colors.purple;
    }
  }

  static const waterChangeType = 'Подмена';

  static bool isWaterChange(String type) => type == waterChangeType;

  static IconData maintenanceIcon(String type) {
    if (type.contains('Подмена')) return Icons.water_drop;
    if (type.contains('Сифонка') || type.contains('Грунт')) {
      return Icons.cleaning_services;
    }
    if (type.contains('Фильтр')) return Icons.filter_alt;
    return Icons.build;
  }

  /// Универсальное разделение метки вида:
  ///
  /// `КОД: Название`
  ///
  /// Для обратной совместимости также понимает:
  /// - `КОД - Название`
  /// - `КОД Название`
  static ({String code, String name}) splitTypeLabel(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      return (code: '', name: '');
    }

    final colon = value.indexOf(':');
    if (colon >= 0) {
      final code = value.substring(0, colon).trim();
      final name = value.substring(colon + 1).trim();
      return (code: code, name: name);
    }

    final dash = value.indexOf(' - ');
    if (dash > 0) {
      return (
        code: value.substring(0, dash).trim(),
        name: value.substring(dash + 3).trim(),
      );
    }

    final space = value.indexOf(' ');
    if (space > 0) {
      return (
        code: value.substring(0, space).trim(),
        name: value.substring(space + 1).trim(),
      );
    }

    return (code: value, name: '');
  }
}