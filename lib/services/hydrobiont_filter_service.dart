// lib/services/hydrobiont_filter_service.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/catalog.dart';

/// Фильтр типов обитателей для сводки населения аквариума.
///
/// Хранит набор ВКЛЮЧЁННЫХ типов. Пустой набор — валидное состояние
/// (пользователь выключил все кнопки), поэтому наличие ключа в
/// SharedPreferences проверяется отдельно, а не по пустоте списка.
class HydrobiontFilterService extends ChangeNotifier {
  static const _prefsKey = 'hydrobiont_visible_types';

  Set<String> _enabled = Catalog.hydrobiontTypes.toSet();
  SharedPreferences? _prefs;

  Set<String> get enabledTypes => Set.unmodifiable(_enabled);

  bool get allEnabled =>
      Catalog.hydrobiontTypes.every((t) => _enabled.contains(t));

  bool get noneEnabled =>
      Catalog.hydrobiontTypes.every((t) => !_enabled.contains(t));

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      if (_prefs?.containsKey(_prefsKey) ?? false) {
        _enabled = (_prefs!.getStringList(_prefsKey) ?? const []).toSet();
      } else {
        _enabled = Catalog.hydrobiontTypes.toSet();
      }
    } catch (e) {
      debugPrint('HydrobiontFilterService: ошибка чтения настроек — $e');
      _enabled = Catalog.hydrobiontTypes.toSet();
    }
    notifyListeners();
  }

  /// Типы вне справочника (например, из импорта) не скрываем никогда,
  /// чтобы данные не пропадали из сводки без возможности их вернуть.
  bool isEnabled(String type) {
    if (!Catalog.hydrobiontTypes.contains(type)) return true;
    return _enabled.contains(type);
  }

  Future<void> toggle(String type) async {
    if (!Catalog.hydrobiontTypes.contains(type)) return;
    if (_enabled.contains(type)) {
      _enabled.remove(type);
    } else {
      _enabled.add(type);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> enableAll() async {
    _enabled = Catalog.hydrobiontTypes.toSet();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.setStringList(_prefsKey, _enabled.toList());
    } catch (e) {
      debugPrint('HydrobiontFilterService: ошибка записи настроек — $e');
    }
  }
}