// lib/services/screen_profile_service.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Тип экрана устройства — влияет на цветовые таблицы тестов UHE.
/// В оригинале это настройка IPS / OLED (ключ "ScreanOLED").
enum TestScreenType { ips, amoled }

extension TestScreenTypeInfo on TestScreenType {
  String get label {
    switch (this) {
      case TestScreenType.ips:
        return 'IPS';
      case TestScreenType.amoled:
        return 'AMOLED';
    }
  }

  String get description {
    switch (this) {
      case TestScreenType.ips:
        return 'Обычный ЖК-экран (IPS, TN, VA)';
      case TestScreenType.amoled:
        return 'OLED / AMOLED / Super AMOLED';
    }
  }

  String get storageValue => name;

  static TestScreenType fromStorage(String? value) {
    switch (value) {
      case 'amoled':
      case 'oled':
      case 'led':
        return TestScreenType.amoled;
      default:
        return TestScreenType.ips;
    }
  }
}

/// Хранит выбранный тип экрана и уведомляет UI об изменении.
class ScreenProfileService extends ChangeNotifier {
  static const _prefsKey = 'test_screen_type';

  TestScreenType _type = TestScreenType.ips;
  SharedPreferences? _prefs;
  bool _ready = false;

  TestScreenType get type => _type;
  bool get isAmoled => _type == TestScreenType.amoled;
  bool get isReady => _ready;

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _type = TestScreenTypeInfo.fromStorage(_prefs?.getString(_prefsKey));
    } catch (e) {
      debugPrint('ScreenProfileService: ошибка чтения настроек — $e');
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> setType(TestScreenType value) async {
    if (_type == value) return;
    _type = value;
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.setString(_prefsKey, value.storageValue);
    } catch (e) {
      debugPrint('ScreenProfileService: ошибка записи настроек — $e');
    }
  }
}