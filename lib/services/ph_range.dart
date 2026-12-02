// lib/services/ph_range.dart
import 'package:shared_preferences/shared_preferences.dart';

/// Диапазон теста pH. Каждый диапазон — свой реактив и своя
/// цветовая таблица в UheEngine (PH5…PH8).
enum PhRange { ph5, ph6, ph7, ph8 }

extension PhRangeInfo on PhRange {
  /// Подпись на переключателе.
  String get label {
    switch (this) {
      case PhRange.ph5:
        return '5.0 - 9.0';
      case PhRange.ph6:
        return '6.0 - 8.0';
      case PhRange.ph7:
        return '7.6 - 8.6';
      case PhRange.ph8:
        return '7.4 - 9.2';
    }
  }

  /// Ключ таблицы в UheEngine.
  String get engineKey {
    switch (this) {
      case PhRange.ph5:
        return 'PH5';
      case PhRange.ph6:
        return 'PH6';
      case PhRange.ph7:
        return 'PH7';
      case PhRange.ph8:
        return 'PH8';
    }
  }

  String get storageValue => name;
}

abstract final class PhRanges {
  static const _prefsKey = 'uhe_ph_range';
  static const _phKeys = {'PH', 'PH5', 'PH6', 'PH7', 'PH8'};

  /// Является ли ключ движка тестом pH (любого диапазона).
  static bool isPhKey(String key) => _phKeys.contains(key.toUpperCase());

  static PhRange fromEngineKey(String key) => PhRange.values.firstWhere(
        (r) => r.engineKey == key.toUpperCase(),
        orElse: () => PhRange.ph5,
      );

  /// Последний выбранный диапазон (общий для экрана инструкции
  /// и экрана сравнения цвета).
  static Future<PhRange> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_prefsKey);
      return PhRange.values.firstWhere(
        (r) => r.storageValue == stored,
        orElse: () => PhRange.ph5,
      );
    } catch (_) {
      return PhRange.ph5;
    }
  }

  static Future<void> save(PhRange range) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, range.storageValue);
    } catch (_) {
      // Настройка не критична — при сбое останется значение по умолчанию.
    }
  }
}