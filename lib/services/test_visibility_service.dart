// lib/services/test_visibility_service.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestVisibilityService extends ChangeNotifier {
  static const _prefsKey = 'visible_test_ids';

  // Тесты, включенные по умолчанию
  static const defaultVisibleIds = [
    'def_test_nh',
    'def_test_no2',
    'def_test_no3',
    'def_test_po4',
  ];

  List<String> _visibleIds = List.from(defaultVisibleIds);
  SharedPreferences? _prefs;

  List<String> get visibleIds => _visibleIds;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final stored = _prefs?.getStringList(_prefsKey);
    if (stored != null && stored.isNotEmpty) {
      _visibleIds = stored;
    } else {
      // Если сохранений нет, используем дефолтные
      _visibleIds = List.from(defaultVisibleIds);
    }
    notifyListeners();
  }

  bool isVisible(String id) => _visibleIds.contains(id);

  Future<void> setVisible(String id, bool value) async {
    if (value) {
      if (!_visibleIds.contains(id)) {
        _visibleIds.add(id);
      }
    } else {
      _visibleIds.remove(id);
    }
    notifyListeners();
    await _prefs?.setStringList(_prefsKey, _visibleIds);
  }

  Future<void> resetToDefaults() async {
    _visibleIds = List.from(defaultVisibleIds);
    notifyListeners();
    await _prefs?.setStringList(_prefsKey, _visibleIds);
  }
}