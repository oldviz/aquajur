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
  static const _defaultPrefsKey = 'hydrobiont_visible_types';

  final String _prefsKey;
  final List<String> _types;

  /// [prefsKey] позволяет создать независимый фильтр с тем же поведением
  /// (например, для Справочника), не смешивая состояние с обитателями.
  /// [types] — свой список типов (например, для Запасов).
  HydrobiontFilterService({
    String prefsKey = _defaultPrefsKey,
    List<String>? types,
  })  : _prefsKey = prefsKey,
        _types = types ?? Catalog.hydrobiontTypes;

  late Set<String> _enabled = _types.toSet();
  SharedPreferences? _prefs;

  Set<String> get enabledTypes => Set.unmodifiable(_enabled);

  bool get allEnabled => _types.every((t) => _enabled.contains(t));

  bool get noneEnabled => _types.every((t) => !_enabled.contains(t));

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      if (_prefs?.containsKey(_prefsKey) ?? false) {
        _enabled = (_prefs!.getStringList(_prefsKey) ?? const []).toSet();
      } else {
        _enabled = _types.toSet();
      }
    } catch (e) {
      debugPrint('HydrobiontFilterService: ошибка чтения настроек — $e');
      _enabled = _types.toSet();
    }
    notifyListeners();
  }

  /// Типы вне справочника (например, из импорта) не скрываем никогда,
  /// чтобы данные не пропадали из сводки без возможности их вернуть.
  bool isEnabled(String type) {
    if (!_types.contains(type)) return true;
    return _enabled.contains(type);
  }

  Future<void> toggle(String type) async {
    if (!_types.contains(type)) return;
    if (_enabled.contains(type)) {
      _enabled.remove(type);
    } else {
      _enabled.add(type);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> enableAll() async {
    _enabled = _types.toSet();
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