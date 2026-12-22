// lib/services/smart_home_status.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'smart_home_log.dart';

/// Результат проверки связи с сервером умного дома.
enum SmartConnectionStatus {
  notConfigured,
  checking,
  ok,
  authError,
  offline,
}

/// Лёгкие проверки доступности HA и SLS-шлюза с журналированием.
class SmartHomeStatus {
  static String _trimBase(String baseUrl) =>
      baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  /// HA: GET /api/ с Bearer-токеном. 200 — связь и токен верны,
  /// 401/403 — ошибка авторизации, остальное/таймаут — нет связи.
  static Future<SmartConnectionStatus> checkHa(
    String? url,
    String? token,
  ) async {
    final u = url?.trim();
    final t = token?.trim();
    if (u == null || u.isEmpty || t == null || t.isEmpty) {
      return SmartConnectionStatus.notConfigured;
    }
    try {
      final response = await http.get(
        Uri.parse('${_trimBase(u)}/api/'),
        headers: {'Authorization': 'Bearer $t'},
      ).timeout(const Duration(seconds: 8));

      final SmartConnectionStatus status;
      final String message;
      if (response.statusCode == 200) {
        status = SmartConnectionStatus.ok;
        message = 'Связь есть, токен принят (HTTP 200)';
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        status = SmartConnectionStatus.authError;
        message = 'Ошибка авторизации (HTTP ${response.statusCode}) — '
            'проверьте Access Token';
      } else {
        status = SmartConnectionStatus.offline;
        message = 'Сервер ответил HTTP ${response.statusCode} — '
            'проверьте адрес';
      }
      await SmartHomeLog.add('HA', status.name, message);
      return status;
    } catch (e) {
      const message = 'Нет связи с сервером (таймаут/сеть)';
      await SmartHomeLog.add('HA', 'offline', '$message: $e');
      return SmartConnectionStatus.offline;
    }
  }

  /// SLS: GET /api/info?token=... success:true — связь и токен верны,
  /// success:false или 401/403 — ошибка авторизации, остальное — нет связи.
  static Future<SmartConnectionStatus> checkSls(
    String? url,
    String? token,
  ) async {
    final u = url?.trim();
    final t = token?.trim();
    if (u == null || u.isEmpty || t == null || t.isEmpty) {
      return SmartConnectionStatus.notConfigured;
    }
    try {
      final uri = Uri.parse('${_trimBase(u)}/api/info')
          .replace(queryParameters: {'token': t});
      final response =
          await http.get(uri).timeout(const Duration(seconds: 8));

      final SmartConnectionStatus status;
      final String message;
      if (response.statusCode == 200) {
        dynamic data;
        try {
          data = jsonDecode(response.body);
        } catch (_) {
          data = null;
        }
        if (data is Map && data['success'] == true) {
          status = SmartConnectionStatus.ok;
          message = 'Связь есть, токен принят';
        } else {
          status = SmartConnectionStatus.authError;
          message = 'Шлюз отклонил запрос (success:false) — '
              'проверьте токен (Settings → Users)';
        }
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        status = SmartConnectionStatus.authError;
        message = 'Ошибка авторизации (HTTP ${response.statusCode})';
      } else {
        status = SmartConnectionStatus.offline;
        message = 'Шлюз ответил HTTP ${response.statusCode} — '
            'проверьте адрес';
      }
      await SmartHomeLog.add('SLS', status.name, message);
      return status;
    } catch (e) {
      const message = 'Нет связи со шлюзом (таймаут/сеть)';
      await SmartHomeLog.add('SLS', 'offline', '$message: $e');
      return SmartConnectionStatus.offline;
    }
  }
}
