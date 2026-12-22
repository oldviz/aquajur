// lib/services/sls_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../database/app_database.dart';
import 'ha_service.dart' show HaService;

/// Устройство в списке SLS-шлюза (для выбора в настройках).
class SlsDevice {
  final String address;
  final String name;
  final String model;

  const SlsDevice({
    required this.address,
    required this.name,
    required this.model,
  });
}

/// Прямая интеграция с SLS-шлюзом (slsys.io) по HTTP API.
/// Авторизация — токен в query-параметре (Settings → Users на шлюзе).
class SlsService {
  /// Локальное значение аквариума важнее глобального.
  static String? effective(String? local, String? fallback) =>
      HaService.effective(local, fallback);

  static String _trimBase(String baseUrl) =>
      baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  static Uri _uri(
    String baseUrl,
    String token,
    String path, [
    Map<String, String> params = const {},
  ]) {
    return Uri.parse('${_trimBase(baseUrl)}$path').replace(
      queryParameters: {...params, 'token': token},
    );
  }

  /// Разбирает ответ шлюза {"success":true,"result":...}.
  static dynamic _result(http.Response response) {
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body);
    if (data is Map && data['success'] == true) return data['result'];
    return null;
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.replaceAll(',', '.'));
    return null;
  }

  /// Температура из кэша шлюза (getStateValue).
  static Future<double?> fetchTemperature(
    Aquarium aquarium, {
    String? fallbackUrl,
    String? fallbackToken,
  }) async {
    final baseUrl = effective(aquarium.slsBaseUrl, fallbackUrl);
    final token = effective(aquarium.slsToken, fallbackToken);
    final dev = aquarium.slsTempDev?.trim();

    if (baseUrl == null || token == null || dev == null || dev.isEmpty) {
      return null;
    }

    try {
      final response = await http.get(
        _uri(baseUrl, token, '/api/zigbee', {
          'dev': dev,
          'action': 'getStateValue',
          'name': 'temperature',
        }),
      ).timeout(const Duration(seconds: 10));
      return _asDouble(_result(response));
    } catch (e) {
      debugPrint('SLS: ошибка температуры ${aquarium.name}: $e');
      return null;
    }
  }

  /// true = включён, false = выключен, null = недоступен.
  static Future<bool?> fetchSwitchState(
    String baseUrl,
    String token,
    String dev,
  ) async {
    try {
      final response = await http.get(
        _uri(baseUrl, token, '/api/zigbee', {
          'dev': dev,
          'action': 'getStateValue',
          'name': 'state',
        }),
      ).timeout(const Duration(seconds: 10));
      final state = _result(response)?.toString().toLowerCase();
      if (state == 'on') return true;
      if (state == 'off') return false;
      return null;
    } catch (e) {
      debugPrint('SLS: ошибка состояния $dev: $e');
      return null;
    }
  }

  /// Включение/выключение устройства (реле, розетка, свет).
  static Future<bool> setSwitch(
    String baseUrl,
    String token,
    String dev,
    bool turnOn,
  ) async {
    try {
      final response = await http.get(
        _uri(baseUrl, token, '/api/zigbee', {
          'dev': dev,
          'action': 'setState',
          'name': 'state',
          'value': turnOn ? 'ON' : 'OFF',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      return data is Map && data['success'] == true;
    } catch (e) {
      debugPrint('SLS: ошибка переключения $dev: $e');
      return false;
    }
  }

  /// Список устройств шлюза для выбора в настройках.
  static Future<List<SlsDevice>> fetchDevices(
    String baseUrl,
    String token,
  ) async {
    final response = await http
        .get(_uri(baseUrl, token, '/api/zigbee/devices'))
        .timeout(const Duration(seconds: 10));
    final result = _result(response);
    if (result is! List) return [];

    final devices = <SlsDevice>[];
    for (final raw in result) {
      if (raw is! Map) continue;
      final ieee = raw['ieeeAddr']?.toString() ?? '';
      final nwk = raw['nwkAddr']?.toString() ?? '';
      final friendly = raw['friendlyName']?.toString() ?? '';
      final model = raw['modelId']?.toString() ?? '';
      final address = ieee.isNotEmpty ? ieee : (nwk.isNotEmpty ? nwk : friendly);
      if (address.isEmpty) continue;
      devices.add(SlsDevice(
        address: address,
        name: friendly.isNotEmpty ? friendly : address,
        model: model,
      ));
    }
    devices.sort((a, b) => a.name.compareTo(b.name));
    return devices;
  }
}
