// lib/services/sls_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../database/app_database.dart';
import 'ha_service.dart' show HaService;
import 'smart_home_log.dart';

/// Устройство в списке SLS-шлюза (для выбора в настройках).
class SlsDevice {
  final String address;
  final String name;
  final String model;

  /// Имена состояний каналов реле: state, state_l1…state_lN.
  final List<String> channels;

  /// Текущие состояния устройства из списка шлюза (объект `st`):
  /// на части прошивок HTTP getStateValue для реле не работает,
  /// а список устройств состояния содержит.
  final Map<String, dynamic> states;

  const SlsDevice({
    required this.address,
    required this.name,
    required this.model,
    this.channels = const [],
    this.states = const {},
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

  /// Достаёт значение из ответа шлюза. Форматы у прошивок разные:
  /// {"success":true,"result":...}, просто result/имя состояния,
  /// объект состояний или число/строка напрямую. Явный success:false
  /// считаем отказом.
  static dynamic _extractValue(http.Response response, String name) {
    if (response.statusCode != 200) return null;
    dynamic data;
    try {
      data = jsonDecode(response.body);
    } catch (_) {
      return null;
    }
    if (data is Map) {
      if (data['success'] == false) return null;
      dynamic value;
      if (data.containsKey('result')) {
        value = data['result'];
      } else if (data.containsKey(name)) {
        value = data[name];
      } else {
        return null;
      }
      // Результат может быть объектом состояний: {"state_l2":"ON"}.
      if (value is Map) {
        if (value.containsKey(name)) return value[name];
        if (value.containsKey('state')) return value['state'];
        if (value.length == 1) return value.values.first;
        return null;
      }
      return value;
    }
    return data;
  }

  /// Приводит значение состояния реле к bool: ON/OFF, true/false, 1/0.
  static bool? _asSwitch(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final s = value?.toString().toLowerCase().trim();
    if (s == 'on' || s == 'true' || s == '1') return true;
    if (s == 'off' || s == 'false' || s == '0') return false;
    return null;
  }

  /// Успех команды: HTTP 200 и нет явного success:false
  /// (обёртки success может не быть вовсе).
  static bool _isOk(http.Response response) {
    if (response.statusCode != 200) return false;
    dynamic data;
    try {
      data = jsonDecode(response.body);
    } catch (_) {
      return true;
    }
    return !(data is Map && data['success'] == false);
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.replaceAll(',', '.'));
    return null;
  }

  static String _snippet(String body) =>
      body.length > 160 ? '${body.substring(0, 160)}…' : body;

  /// Читает состояние устройства: сначала GET, при пустом ответе — POST
  /// (старые прошивки шлюза могут принимать только POST).
  static Future<dynamic> _readStateValue(
    String baseUrl,
    String token,
    String dev,
    String name,
  ) async {
    final params = {'dev': dev, 'action': 'getStateValue', 'name': name};
    final getResp = await http
        .get(_uri(baseUrl, token, '/api/zigbee', params))
        .timeout(const Duration(seconds: 10));
    final value = _extractValue(getResp, name);
    if (value != null) return value;
    final postResp = await http
        .post(_uri(baseUrl, token, '/api/zigbee', params))
        .timeout(const Duration(seconds: 10));
    return _extractValue(postResp, name);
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
      return _asDouble(await _readStateValue(baseUrl, token, dev, 'temperature'));
    } catch (e) {
      debugPrint('SLS: ошибка температуры ${aquarium.name}: $e');
      return null;
    }
  }

  /// true = включён, false = выключен, null = недоступен.
  /// [stateName] — имя состояния канала реле ('state', 'state_l1'…).
  ///
  /// Сначала HTTP getStateValue (GET→POST); если прошивка его не
  /// отдаёт для реле — берём состояние из списка устройств (объект `st`),
  /// который на таких прошивках работает.
  static Future<bool?> fetchSwitchState(
    String baseUrl,
    String token,
    String dev, {
    String stateName = 'state',
  }) async {
    try {
      final value = await _readStateValue(baseUrl, token, dev, stateName);
      final parsed = _asSwitch(value);
      if (parsed != null) return parsed;
      final states = await fetchDeviceStates(baseUrl, token, dev);
      return _asSwitch(states[stateName]);
    } catch (e) {
      debugPrint('SLS: ошибка состояния $dev: $e');
      return null;
    }
  }

  /// Состояния устройства из списка шлюза (объект `st`).
  /// Пустая карта, если устройство не найдено.
  static Future<Map<String, dynamic>> fetchDeviceStates(
    String baseUrl,
    String token,
    String dev,
  ) async {
    final devices = await fetchDevices(baseUrl, token);
    for (final d in devices) {
      if (d.address == dev) return d.states;
    }
    return const {};
  }

  /// Включение/выключение устройства (реле, розетка, свет).
  /// [stateName] — имя состояния канала реле ('state', 'state_l1'…).
  /// [turnOn] — явное целевое состояние (ON/OFF), без TOGGLE.
  ///
  /// Совместимость с прошивками: HTTP GET → HTTP POST → нативная
  /// Lua-команда zigbee.set через evalCode. Все ступени ставят ОДНО
  /// и то же явное значение, поэтому повтор идемпотентен и свет
  /// не переключается дважды (TOGGLE инвертировал бы при каждой попытке).
  static Future<bool> setSwitch(
    String baseUrl,
    String token,
    String dev,
    bool turnOn, {
    String stateName = 'state',
  }) async {
    final value = turnOn ? 'ON' : 'OFF';
    final params = {
      'dev': dev,
      'action': 'setState',
      'name': stateName,
      'value': value,
    };
    try {
      final getResp = await http
          .get(_uri(baseUrl, token, '/api/zigbee', params))
          .timeout(const Duration(seconds: 10));
      if (_isOk(getResp)) return true;
      var last = 'GET HTTP ${getResp.statusCode}: ${_snippet(getResp.body)}';

      final postResp = await http
          .post(_uri(baseUrl, token, '/api/zigbee', params))
          .timeout(const Duration(seconds: 10));
      if (_isOk(postResp)) return true;
      last = 'POST HTTP ${postResp.statusCode}: ${_snippet(postResp.body)}';

      // Lua-путь: то же явное значение (идемпотентно).
      final lua = 'zigbee.set("$dev", "$stateName", "$value")';
      if (await evalCode(baseUrl, token, lua)) return true;

      await SmartHomeLog.add(
        'SLS',
        'error',
        'setState $dev $stateName=$value: не сработали GET/POST/Lua. $last',
      );
      return false;
    } catch (e) {
      debugPrint('SLS: ошибка переключения $dev: $e');
      await SmartHomeLog.add(
          'SLS', 'error', 'setState $dev $stateName=$value: $e');
      return false;
    }
  }

  /// Обнаружение каналов реле: имена состояний (state, state_l1…l8),
  /// которые отдают значения — опрос кэша + объект `st` списка устройств.
  static Future<List<String>> fetchDeviceChannels(
    String baseUrl,
    String token,
    String dev,
  ) async {
    const names = [
      'state',
      'state_l1', 'state_l2', 'state_l3', 'state_l4',
      'state_l5', 'state_l6', 'state_l7', 'state_l8',
    ];
    final values = await fetchDeviceValues(baseUrl, token, dev, names);
    final channels = values.keys
        .where((k) => RegExp(r'^state(_l\d+)?$').hasMatch(k))
        .toList()
      ..sort();
    return channels;
  }

  /// Значения состояний устройства (температура, батарея, сигнал…).
  /// Отсутствующие/недоступные состояния в результат не попадают.
  static Future<Map<String, dynamic>> fetchDeviceValues(
    String baseUrl,
    String token,
    String dev,
    List<String> names,
  ) async {
    final result = <String, dynamic>{};
    await Future.wait(names.map((name) async {
      try {
        final value = await _readStateValue(baseUrl, token, dev, name);
        if (value != null) result[name] = value;
      } catch (e) {
        debugPrint('SLS: ошибка чтения $name у $dev: $e');
      }
    }));
    // Чего HTTP getStateValue не отдал — добираем из списка устройств.
    final missing = names.where((n) => !result.containsKey(n)).toList();
    if (missing.isNotEmpty) {
      try {
        final states = await fetchDeviceStates(baseUrl, token, dev);
        for (final n in missing) {
          if (states[n] != null) result[n] = states[n];
        }
      } catch (e) {
        debugPrint('SLS: список устройств недоступен: $e');
      }
    }
    return result;
  }

  /// Показатели датчика: температура, батарея (%), уровень сигнала.
  static Future<Map<String, dynamic>> fetchSensorInfo(
    String baseUrl,
    String token,
    String dev,
  ) =>
      fetchDeviceValues(
          baseUrl, token, dev, ['temperature', 'battery', 'linkquality']);

  /// Список устройств шлюза для выбора в настройках.
  /// Формат ответа у прошивок разный: массив устройств, объект
  /// «адрес → устройство», с обёрткой success или без — разбираем все.
  static Future<List<SlsDevice>> fetchDevices(
    String baseUrl,
    String token,
  ) async {
    final response = await http
        .get(_uri(baseUrl, token, '/api/zigbee/devices'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    String snippet() => response.body.length > 160
        ? '${response.body.substring(0, 160)}…'
        : response.body;

    dynamic data;
    try {
      data = jsonDecode(response.body);
    } catch (_) {
      data = null;
    }
    if (data == null) {
      throw Exception('ответ не JSON: ${snippet()}');
    }
    if (data is Map && data['success'] == false) {
      throw Exception('шлюз отклонил запрос (success:false) — '
          'проверьте токен. Ответ: ${snippet()}');
    }

    // Снимаем обёртку success/result, если она есть.
    dynamic list = data;
    if (data is Map) {
      list = data['result'] ?? data;
    }

    final devices = <SlsDevice>[];
    void addDevice(Map raw, [String? fallbackAddress]) {
      final ieee = raw['ieeeAddr']?.toString() ?? '';
      final nwk = raw['nwkAddr']?.toString() ?? '';
      final friendly = (raw['friendlyName'] ??
              raw['friendly_name'] ??
              raw['name'])
          ?.toString() ??
          '';
      final model =
          (raw['modelId'] ?? raw['ModelId'])?.toString() ?? '';
      final address = ieee.isNotEmpty
          ? ieee
          : (nwk.isNotEmpty
              ? nwk
              : (friendly.isNotEmpty ? friendly : (fallbackAddress ?? '')));
      if (address.isEmpty) return;

      // Состояния устройства: в списке шлюза лежат в объекте `st`
      // (реже `states`). Каналы реле — ключи state/state_lN.
      final rawStates = (raw['st'] is Map ? raw['st'] : raw['states']) as Map?;
      final states = <String, dynamic>{};
      final channels = <String>{};
      final stateKey = RegExp(r'^state(_l\d+)?$');
      if (rawStates != null) {
        for (final e in rawStates.entries) {
          states[e.key.toString()] = e.value;
          if (stateKey.hasMatch(e.key.toString())) {
            channels.add(e.key.toString());
          }
        }
      }
      for (final key in raw.keys) {
        if (stateKey.hasMatch(key.toString())) channels.add(key.toString());
      }
      final sortedChannels = channels.toList()..sort();

      devices.add(SlsDevice(
        address: address,
        name: friendly.isNotEmpty ? friendly : address,
        model: model,
        channels: sortedChannels,
        states: states,
      ));
    }

    if (list is List) {
      for (final raw in list) {
        if (raw is Map) addDevice(raw);
      }
    } else if (list is Map) {
      // Объект «адрес → устройство».
      for (final entry in list.entries) {
        final raw = entry.value;
        if (raw is Map) addDevice(raw, entry.key.toString());
      }
    } else {
      throw Exception('неизвестный формат списка: ${snippet()}');
    }

    devices.sort((a, b) => a.name.compareTo(b.name));
    return devices;
  }

  // ── Файлы и скрипты шлюза (логгер температуры) ───────────────────

  /// Имя скрипта/файла логгера аквариума.
  static String loggerName(String aquariumId) => 'aq_temp_$aquariumId';

  /// Читает файл шлюза (тело ответа — содержимое файла).
  static Future<String?> readFile(
    String baseUrl,
    String token,
    String path,
  ) async {
    final response = await http
        .get(_uri(baseUrl, token, '/api/storage', {'path': path}))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    return response.body;
  }

  /// Записывает файл шлюза (перезапись).
  static Future<bool> writeFile(
    String baseUrl,
    String token,
    String path,
    String content,
  ) async {
    final response = await http
        .post(_uri(baseUrl, token, '/api/storage', {
          'path': path,
          'plain': content,
        }))
        .timeout(const Duration(seconds: 15));
    return _isOk(response);
  }

  /// Исполняет Lua-код на шлюзе.
  static Future<bool> evalCode(
    String baseUrl,
    String token,
    String code,
  ) async {
    final response = await http
        .get(_uri(baseUrl, token, '/api/scripts', {
          'action': 'evalCode',
          'plain': code,
        }))
        .timeout(const Duration(seconds: 15));
    return _isOk(response);
  }

  /// CSV логгера аквариума: строки «unix-секунды,температура».
  static Future<String?> readLoggerCsv(
    String baseUrl,
    String token,
    String aquariumId,
  ) =>
      readFile(baseUrl, token, '/int/${loggerName(aquariumId)}.csv');

  /// Разворачивает логгер на шлюзе: пишет Lua-скрипт и ставит cron.
  /// Логгер дописывает показания в CSV и ротирует файл > 512 КБ
  /// (оставляет свежую половину) — внутренняя флеш не забивается.
  static Future<bool> deployLogger(
    String baseUrl,
    String token,
    String aquariumId,
    String dev, {
    int intervalMinutes = 30,
  }) async {
    final name = loggerName(aquariumId);
    final script = '''
-- Лог температуры аквариума. Развёрнуто приложением Aquarium Journal.
local dev = "$dev"
local file = "/int/$name.csv"
local t = zigbee.value(dev, "temperature")
if t ~= nil then
  os.fileWrite(file, tostring(os.time()) .. "," .. tostring(t) .. "\\n", true)
  local size = os.fileSize(file)
  if size ~= nil and size > 524288 then
    local data = os.fileRead(file)
    if data ~= nil then
      local half = string.sub(data, math.floor(#data / 2))
      local nl = string.find(half, "\\n", 1, true)
      if nl ~= nil then half = string.sub(half, nl + 1) end
      os.fileWrite(file, half, false)
    end
  end
end
''';
    final wrote =
        await writeFile(baseUrl, token, '/int/$name.lua', script);
    if (!wrote) return false;

    final cron = intervalMinutes >= 60
        ? '0 */${intervalMinutes ~/ 60} * * *'
        : '*/$intervalMinutes * * * *';
    return evalCode(
      baseUrl,
      token,
      'scripts.removeCron("$name")\nscripts.addCron("$name", "$cron")',
    );
  }

  /// Расписание света на шлюзе из нескольких диапазонов (HH:MM).
  /// Пустой [dev] или пустой список диапазонов снимает расписание.
  ///
  /// ИМЕННОЙ скрипт `aq_light_<id>.lua` + cron по имени: файл виден
  /// в Actions→Files, removeCron по имени корректно обновляет расписание.
  /// Скрипт хранит таблицу «минута суток → ON/OFF» и сам решает, что
  /// подать при срабатывании cron на любой из границ диапазонов.
  /// Время шлюза должно быть синхронизировано (NTP).
  static Future<bool> applyLightSchedule(
    String baseUrl,
    String token,
    String lightId, {
    required String dev,
    required List<({String start, String end})> intervals,
    String stateName = 'state',
  }) async {
    final name = 'aq_light_$lightId';

    final valid = <({int on, int off})>[];
    for (final iv in intervals) {
      final on = _parseHm(iv.start);
      final off = _parseHm(iv.end);
      if (on != null && off != null) {
        valid.add((on: on.$1 * 60 + on.$2, off: off.$1 * 60 + off.$2));
      }
    }

    if (dev.trim().isEmpty || valid.isEmpty) {
      return evalCode(baseUrl, token, 'scripts.removeCron("$name")');
    }

    final actions = <int, String>{};
    final cronSet = <String>{};
    for (final v in valid) {
      actions[v.on] = 'ON';
      actions[v.off] = 'OFF';
      cronSet.add('${v.on % 60} ${v.on ~/ 60} * * *');
      cronSet.add('${v.off % 60} ${v.off ~/ 60} * * *');
    }
    final tableEntries =
        actions.entries.map((e) => '[${e.key}] = "${e.value}"').join(', ');
    final script = '''
-- Расписание света. Развёрнуто приложением Aquarium Journal.
local dev = "$dev"
local ch = "$stateName"
local actions = { $tableEntries }
local a = actions[Event.Time.hour * 60 + Event.Time.min]
if a then zigbee.set(dev, ch, a) end
''';
    final wrote = await writeFile(baseUrl, token, '/int/$name.lua', script);
    if (!wrote) {
      await SmartHomeLog.add('SLS', 'error',
          'Расписание $name: шлюз не принял файл скрипта');
      return false;
    }

    final crons = cronSet.toList()..sort();
    final code = 'scripts.removeCron("$name")\n'
        '${crons.map((c) => 'scripts.addCron("$name", "$c")').join('\n')}';
    final ok = await evalCode(baseUrl, token, code);
    if (!ok) {
      await SmartHomeLog.add('SLS', 'error',
          'Расписание $name: шлюз отклонил команды cron (evalCode)');
      return false;
    }

    final confirmed = await _cronPresent(baseUrl, token, name, crons);
    await SmartHomeLog.add(
      'SLS',
      confirmed ? 'ok' : 'error',
      'Расписание $name (${valid.length} диапазон(ов), канал $stateName): '
      '${confirmed ? 'подтверждено шлюзом' : 'команды приняты, но cron не найден в списке скриптов'}',
    );
    return ok;
  }

  /// Есть ли у скрипта [name] все указанные cron-расписания
  /// (GET /api/scripts). Формат ответа у прошивок разный — разбираем
  /// и массив, и обёртку result/scripts.
  static Future<bool> _cronPresent(
    String baseUrl,
    String token,
    String name,
    List<String> schedules,
  ) async {
    try {
      final resp = await http
          .get(_uri(baseUrl, token, '/api/scripts'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return false;
      dynamic data = jsonDecode(resp.body);
      if (data is Map) data = data['result'] ?? data['scripts'];
      if (data is! List) return false;
      for (final s in data) {
        if (s is Map && s['name'] == name) {
          final cron = s['cron'];
          if (cron is List) {
            return schedules.every(cron.contains);
          }
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static (int, int)? _parseHm(String value) {
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return (h, m);
  }
}
