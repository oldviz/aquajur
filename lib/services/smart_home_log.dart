// lib/services/smart_home_log.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Запись журнала проверок связи с умным домом.
class SmartHomeLogEntry {
  final DateTime time;
  final String backend; // 'HA' | 'SLS'
  final String status; // ok | auth | offline | error
  final String message;

  const SmartHomeLogEntry({
    required this.time,
    required this.backend,
    required this.status,
    required this.message,
  });

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'backend': backend,
        'status': status,
        'message': message,
      };

  static SmartHomeLogEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final time = DateTime.tryParse(raw['time']?.toString() ?? '');
    if (time == null) return null;
    return SmartHomeLogEntry(
      time: time,
      backend: raw['backend']?.toString() ?? '?',
      status: raw['status']?.toString() ?? 'error',
      message: raw['message']?.toString() ?? '',
    );
  }
}

/// Локальный журнал проверок авторизации/связи (не синхронизируется).
class SmartHomeLog {
  static const _key = 'smart_home_log';
  static const _maxEntries = 200;

  static Future<void> add(
    String backend,
    String status,
    String message,
  ) async {
    // Журнал не должен ломать основной поток при сбое хранилища.
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_key) ?? [];
      list.insert(
        0,
        jsonEncode(SmartHomeLogEntry(
          time: DateTime.now(),
          backend: backend,
          status: status,
          message: message,
        ).toJson()),
      );
      if (list.length > _maxEntries) {
        list.removeRange(_maxEntries, list.length);
      }
      await prefs.setStringList(_key, list);
    } catch (e) {
      debugPrint('SmartHomeLog: не удалось записать событие — $e');
    }
  }

  static Future<List<SmartHomeLogEntry>> entries() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? [];
    final result = <SmartHomeLogEntry>[];
    for (final raw in list) {
      try {
        final entry = SmartHomeLogEntry.fromJson(jsonDecode(raw));
        if (entry != null) result.add(entry);
      } catch (_) {
        // битую запись пропускаем
      }
    }
    return result;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
