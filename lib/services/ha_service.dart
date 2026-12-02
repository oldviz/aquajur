// lib/services/ha_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../database/app_database.dart';

/// Точка истории температуры из Home Assistant.
class HaTemperaturePoint {
  final DateTime time;
  final double value;
  const HaTemperaturePoint({required this.time, required this.value});
}

class HaService {
  /// Локальное значение аквариума важнее глобального (из настроек).
  static String? effective(String? local, String? fallback) {
    final l = local?.trim();
    if (l != null && l.isNotEmpty) return l;
    final f = fallback?.trim();
    return (f != null && f.isNotEmpty) ? f : null;
  }

  static String _trimBase(String baseUrl) =>
      baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  static Future<double?> fetchTemperature(
    Aquarium aquarium, {
    String? fallbackUrl,
    String? fallbackToken,
  }) async {
    final baseUrl = effective(aquarium.haBaseUrl, fallbackUrl);
    final token = effective(aquarium.haAccessToken, fallbackToken);
    final entityId = aquarium.haTempEntityId?.trim();

    if (baseUrl == null ||
        token == null ||
        entityId == null ||
        entityId.isEmpty) {
      return null;
    }

    try {
      final response = await http
          .get(
            Uri.parse('${_trimBase(baseUrl)}/api/states/$entityId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      final stateValue = data['state'];
      if (stateValue is num) return stateValue.toDouble();
      if (stateValue is String) {
        return double.tryParse(stateValue.replaceAll(',', '.'));
      }
      return null;
    } catch (e) {
      debugPrint('HA: ошибка температуры ${aquarium.name}: $e');
      return null;
    }
  }

/// История изменения температуры через API history.
  ///
  /// ВАЖНО:
  /// - всегда передаём end_time: без него HA отдаёт только первые 24 часа
  ///   запрошенного периода, а не данные до текущего момента;
  /// - НЕ используем minimal_response: с ним приходят только первая
  ///   и последняя точки за период.
  ///
  /// [until] — конец периода. Если не задан, используется текущее время.
  static Future<List<HaTemperaturePoint>> fetchTemperatureHistory(
    String baseUrl,
    String token,
    String entityId,
    DateTime since, {
    DateTime? until,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final startIso = since.toUtc().toIso8601String();
    final endIso = (until ?? DateTime.now()).toUtc().toIso8601String();

    final uri = Uri.parse(
      '${_trimBase(baseUrl)}/api/history/period/$startIso'
      '?filter_entity_id=$entityId'
      '&end_time=$endIso'
      '&no_attributes',
    );

    final response = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    final points = <HaTemperaturePoint>[];

    // Ответ HA: список списков состояний по каждому запрошенному объекту.
    if (decoded is List && decoded.isNotEmpty && decoded.first is List) {
      for (final raw in decoded.first as List) {
        if (raw is! Map) continue;

        final state = raw['state'];
        final changed = raw['last_changed'] ?? raw['last_updated'];

        double? value;
        if (state is num) value = state.toDouble();
        if (state is String) {
          value = double.tryParse(state.replaceAll(',', '.'));
        }

        final time = changed is String ? DateTime.tryParse(changed) : null;

        // 'unavailable'/'unknown' и прочие нечисловые состояния пропускаем.
        if (value != null && time != null) {
          points.add(HaTemperaturePoint(time: time.toLocal(), value: value));
        }
      }
    }

    points.sort((a, b) => a.time.compareTo(b.time));
    return points;
  }

  /// true = включён, false = выключен, null = недоступен/не определён.
  static Future<bool?> fetchSwitchState(
    String baseUrl,
    String token,
    String entityId,
  ) async {
    try {
      final response = await http
          .get(
            Uri.parse('${_trimBase(baseUrl)}/api/states/$entityId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;

      final state = jsonDecode(response.body)['state'];
      if (state == 'on') return true;
      if (state == 'off') return false;
      return null;
    } catch (e) {
      debugPrint('HA: ошибка состояния $entityId: $e');
      return null;
    }
  }

  /// Включение/выключение. Домен берётся из самого entity_id
  /// (switch.*, light.* и т.п.).
  static Future<bool> setSwitch(
    String baseUrl,
    String token,
    String entityId,
    bool turnOn,
  ) async {
    try {
      final domain =
          entityId.contains('.') ? entityId.split('.').first : 'switch';
      final service = turnOn ? 'turn_on' : 'turn_off';

      final response = await http
          .post(
            Uri.parse('${_trimBase(baseUrl)}/api/services/$domain/$service'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'entity_id': entityId}),
          )
          .timeout(const Duration(seconds: 10));

      return response.statusCode == 200;
    } catch (e) {
      debugPrint('HA: ошибка переключения $entityId: $e');
      return false;
    }
  }
}