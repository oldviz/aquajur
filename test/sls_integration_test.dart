import 'dart:convert';
import 'dart:io' as io;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/aquarium_ha_settings_screen.dart';
import 'package:aquarium_journal/screens/aquarium_lights_screen.dart';
import 'package:aquarium_journal/services/sls_service.dart';
import 'package:aquarium_journal/services/sls_temperature_archive.dart';
import 'package:aquarium_journal/services/smart_home_log.dart';

void main() {
  late io.HttpServer server;
  late String baseUrl;
  String? lastSetStateValue;
  String? lastSetStateName;
  String? lastEvalCode;
  final files = <String, String>{};
  var devicesMode = 'wrapped';
  var zigbeeRaw = false;
  var nestedState = false;
  var failSetState = false;
  var failEval = false;
  var failGetState = false;
  final crons = <String, List<String>>{};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    lastSetStateValue = null;
    lastSetStateName = null;
    lastEvalCode = null;
    files.clear();
    crons.clear();
    devicesMode = 'wrapped';
    zigbeeRaw = false;
    nestedState = false;
    failSetState = false;
    failEval = false;
    failGetState = false;
    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final q = req.uri.queryParameters;
      if (q['token'] != 'tok') {
        req.response
          ..statusCode = 200
          ..headers.contentType = io.ContentType.json
          ..write(jsonEncode({'success': false}));
        await req.response.close();
        return;
      }

      // Файловое хранилище шлюза.
      if (req.uri.path == '/api/storage') {
        final path = q['path'] ?? '';
        if (req.method == 'POST') {
          files[path] = q['plain'] ?? '';
          req.response
            ..statusCode = 200
            ..headers.contentType = io.ContentType.json
            ..write(jsonEncode({'success': true}));
        } else if (files.containsKey(path)) {
          req.response
            ..statusCode = 200
            ..write(files[path]);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
        return;
      }

      // Скрипты: evalCode (с реестром cron) и список скриптов.
      if (req.uri.path == '/api/scripts') {
        if (q['action'] == 'evalCode') {
          lastEvalCode = q['plain'];
          if (!failEval) {
            for (final line in (q['plain'] ?? '').split('\n')) {
              final rm = RegExp(r'scripts\.removeCron\("([^"]+)"\)')
                  .firstMatch(line);
              if (rm != null) {
                crons.remove(rm.group(1));
                continue;
              }
              final add =
                  RegExp(r'scripts\.addCron\("([^"]+)",\s*"([^"]+)"\)')
                      .firstMatch(line);
              if (add != null) {
                crons
                    .putIfAbsent(add.group(1)!, () => [])
                    .add(add.group(2)!);
              }
            }
          }
          req.response
            ..statusCode = 200
            ..headers.contentType = io.ContentType.json
            ..write(jsonEncode({'success': !failEval}));
        } else {
          req.response
            ..statusCode = 200
            ..headers.contentType = io.ContentType.json
            ..write(jsonEncode([
              for (final e in crons.entries)
                {'name': e.key, 'cron': e.value},
            ]));
        }
        await req.response.close();
        return;
      }

      dynamic body;
      if (req.uri.path == '/api/zigbee/devices') {
        const deviceA = {
          'ieeeAddr': '0xdef',
          'friendlyName': 'Датчик',
          'modelId': 'SNZB-02',
          'st': {
            'temperature': 25.3,
            'battery': 87,
            'linkquality': 120,
          },
        };
        const deviceB = {
          'ieeeAddr': '0xabc',
          'friendlyName': 'Лампа',
          'modelId': 'TS0001',
          'state_l1': 'OFF',
          'state_l2': 'ON',
          'st': {
            'state_l1': 'OFF',
            'state_l2': 'ON',
            'linkquality': 120,
          },
        };
        switch (devicesMode) {
          case 'rawList':
            // Без обёртки success — просто массив.
            req.response
              ..statusCode = 200
              ..headers.contentType = io.ContentType.json
              ..write(jsonEncode([deviceA, deviceB]));
            await req.response.close();
            return;
          case 'keyedMap':
            // Объект «адрес → устройство».
            req.response
              ..statusCode = 200
              ..headers.contentType = io.ContentType.json
              ..write(jsonEncode({'0xdef': deviceA, '0xabc': deviceB}));
            await req.response.close();
            return;
          case 'reject':
            body = {'success': false};
          case 'altKeys':
            req.response
              ..statusCode = 200
              ..headers.contentType = io.ContentType.json
              ..write(jsonEncode([
                {
                  'ieeeAddr': '0xdef',
                  'friendly_name': 'Датчик',
                  'ModelId': 'SNZB-02',
                },
              ]));
            await req.response.close();
            return;
          default:
            body = {
              'success': true,
              'result': [deviceA, deviceB],
            };
        }
      } else if (req.uri.path == '/api/zigbee') {
        switch (q['action']) {
          case 'getStateValue':
            final name = q['name'];
            final known = {
              'temperature': 25.3,
              'battery': 87,
              'linkquality': 120,
              'state': 'ON',
              'state_l1': 'ON',
              'state_l2': 'ON',
            };
            if (failGetState || !known.containsKey(name)) {
              body = {'success': false};
            } else if (nestedState && name == 'state_l2') {
              // Результат — объект состояний, а не скаляр.
              body = {
                'success': true,
                'result': {'state_l2': 'ON'},
              };
            } else {
              final value = known[name];
              body = zigbeeRaw
                  ? (value is num ? value : {name!: value})
                  : {'success': true, 'result': value};
            }
          case 'setState':
            lastSetStateValue = q['value'];
            lastSetStateName = q['name'];
            body = failSetState
                ? {'success': false}
                : (zigbeeRaw ? {'ok': true} : {'success': true, 'result': {}});
          default:
            body = {'success': false};
        }
      } else {
        body = {'success': false};
      }
      req.response
        ..statusCode = 200
        ..headers.contentType = io.ContentType.json
        ..write(jsonEncode(body));
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  group('SlsService', () {
    // flutter_test подменяет HttpClient заглушкой (400 на все запросы) —
    // снимаем глобальный override на время сетевого теста.
    Future<void> withRealHttp(Future<void> Function() body) async {
      final previous = io.HttpOverrides.current;
      io.HttpOverrides.global = null;
      try {
        await body();
      } finally {
        io.HttpOverrides.global = previous;
      }
    }

    test('температура, состояние и команда', () async {
      await withRealHttp(() async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final id = await db.createAquarium(
          name: 'Тест',
          volume: 100,
          l: 80,
          w: 35,
          h: 45,
          glassThicknessMm: 6,
          airGapCm: 2,
          substrateHeightCm: 3,
          substrateDisplacementFactor: 0.5,
        );
        // Новый аквариум по умолчанию на HA-бэкенде.
        var aq = await db.getAquariumById(id);
        expect(aq!.smartBackend, 'ha');

        await db.updateAquariumSmart(
          id,
          smartBackend: 'sls',
          slsBaseUrl: baseUrl,
          slsToken: 'tok',
          slsTempDev: '0xdef',
        );
        aq = await db.getAquariumById(id);

        expect(await SlsService.fetchTemperature(aq!), 25.3);
        expect(await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc'),
            isTrue);
        expect(await SlsService.setSwitch(baseUrl, 'tok', '0xabc', false),
            isTrue);
        expect(lastSetStateValue, 'OFF');

        // Неверный токен — недоступно, без исключений.
        expect(await SlsService.fetchSwitchState(baseUrl, 'bad', '0xabc'),
            isNull);
        expect(await SlsService.setSwitch(baseUrl, 'bad', '0xabc', true),
            isFalse);
      });
    });

    test('список устройств сортируется по имени', () async {
      await withRealHttp(() async {
        final devices = await SlsService.fetchDevices(baseUrl, 'tok');
        expect(devices.map((d) => d.name), ['Датчик', 'Лампа']);
        expect(devices.first.address, '0xdef');
        expect(devices.first.model, 'SNZB-02');
      });
    });

    test('список устройств: массив без обёртки и объект по адресам',
        () async {
      await withRealHttp(() async {
        devicesMode = 'rawList';
        var devices = await SlsService.fetchDevices(baseUrl, 'tok');
        expect(devices.length, 2);
        expect(devices.first.address, '0xdef');

        devicesMode = 'keyedMap';
        devices = await SlsService.fetchDevices(baseUrl, 'tok');
        expect(devices.length, 2);
        expect(devices.map((d) => d.address), containsAll(['0xabc', '0xdef']));

        devicesMode = 'altKeys';
        devices = await SlsService.fetchDevices(baseUrl, 'tok');
        expect(devices.single.name, 'Датчик');
        expect(devices.single.model, 'SNZB-02');

        devicesMode = 'reject';
        expect(
          () => SlsService.fetchDevices(baseUrl, 'tok'),
          throwsA(isA<Exception>()),
        );
      });
    });

    test('температура и состояние без обёртки success', () async {
      await withRealHttp(() async {
        zigbeeRaw = true;
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final id = await db.createAquarium(
          name: 'Тест',
          volume: 100,
          l: 80,
          w: 35,
          h: 45,
          glassThicknessMm: 6,
          airGapCm: 2,
          substrateHeightCm: 3,
          substrateDisplacementFactor: 0.5,
        );
        await db.updateAquariumSmart(
          id,
          smartBackend: 'sls',
          slsBaseUrl: baseUrl,
          slsToken: 'tok',
          slsTempDev: '0xdef',
        );
        final aq = (await db.getAquariumById(id))!;

        // Ответ-число напрямую.
        expect(await SlsService.fetchTemperature(aq), 25.3);
        // Ответ-объект состояний без обёртки.
        expect(await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc'),
            isTrue);
        // Команда без success-обёртки считается успешной.
        expect(await SlsService.setSwitch(baseUrl, 'tok', '0xabc', false),
            isTrue);
        expect(lastSetStateValue, 'OFF');
      });
    });

    test('канал реле: команды используют имя состояния канала', () async {
      await withRealHttp(() async {
        expect(
          await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc',
              stateName: 'state_l2'),
          isTrue,
        );
        expect(
          await SlsService.setSwitch(baseUrl, 'tok', '0xabc', false,
              stateName: 'state_l2'),
          isTrue,
        );
        expect(lastSetStateName, 'state_l2');
        expect(lastSetStateValue, 'OFF');
      });
    });

    test('показатели датчика: температура, батарея, сигнал', () async {
      await withRealHttp(() async {
        final info = await SlsService.fetchSensorInfo(baseUrl, 'tok', '0xdef');
        expect(info['temperature'], 25.3);
        expect(info['battery'], 87);
        expect(info['linkquality'], 120);
      });
    });

    test('каналы устройства из списка устройств', () async {
      await withRealHttp(() async {
        final devices = await SlsService.fetchDevices(baseUrl, 'tok');
        final relay = devices.firstWhere((d) => d.address == '0xabc');
        expect(relay.channels, ['state_l1', 'state_l2']);
      });
    });

    test('каналы опросом кэша: только существующие состояния', () async {
      await withRealHttp(() async {
        final channels =
            await SlsService.fetchDeviceChannels(baseUrl, 'tok', '0xabc');
        expect(channels, ['state', 'state_l1', 'state_l2']);
      });
    });

    test('состояние и каналы из списка (st), когда getStateValue сломан',
        () async {
      await withRealHttp(() async {
        failGetState = true;
        expect(
          await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc',
              stateName: 'state_l2'),
          isTrue,
        );
        expect(
          await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc',
              stateName: 'state_l1'),
          isFalse,
        );
        final channels =
            await SlsService.fetchDeviceChannels(baseUrl, 'tok', '0xabc');
        expect(channels, ['state_l1', 'state_l2']);
        final info = await SlsService.fetchSensorInfo(baseUrl, 'tok', '0xdef');
        expect(info['temperature'], 25.3);
        expect(info['battery'], 87);
        expect(info['linkquality'], 120);
      });
    });

    test('состояние канала из вложенного объекта', () async {
      await withRealHttp(() async {
        nestedState = true;
        expect(
          await SlsService.fetchSwitchState(baseUrl, 'tok', '0xabc',
              stateName: 'state_l2'),
          isTrue,
        );
        // Всегда явное значение, без TOGGLE.
        expect(
          await SlsService.setSwitch(baseUrl, 'tok', '0xabc', false,
              stateName: 'state_l2'),
          isTrue,
        );
        expect(lastSetStateValue, 'OFF');
      });
    });

    test('отказ setState попадает в журнал с ответом шлюза', () async {
      await withRealHttp(() async {
        failSetState = true;
        failEval = true; // Lua-путь тоже недоступен.
        expect(
          await SlsService.setSwitch(baseUrl, 'tok', '0xabc', true),
          isFalse,
        );
        final entries = await SmartHomeLog.entries();
        expect(entries.first.backend, 'SLS');
        expect(entries.first.message, contains('setState'));
        expect(entries.first.message, contains('GET/POST/Lua'));
      });
    });

    test('HTTP setState отказал — сработал Lua-путь zigbee.set', () async {
      await withRealHttp(() async {
        failSetState = true; // GET и POST отклоняют, evalCode работает.
        expect(
          await SlsService.setSwitch(baseUrl, 'tok', '0xabc', true,
              stateName: 'state_l2'),
          isTrue,
        );
        expect(lastEvalCode, contains('zigbee.set("0xabc", "state_l2", "ON")'));

        // Повтор той же команды идемпотентен (Lua ставит то же значение).
        expect(
          await SlsService.setSwitch(baseUrl, 'tok', '0xabc', true,
              stateName: 'state_l2'),
          isTrue,
        );
        expect(lastEvalCode, contains('zigbee.set("0xabc", "state_l2", "ON")'));
        expect(lastEvalCode, isNot(contains('zigbee.value')));
      });
    });
  });

  group('канал реле в БД и синхронизации', () {
    late AppDatabase db;
    late String aqId;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      aqId = await db.createAquarium(
        name: 'Тест',
        volume: 100,
        l: 80,
        w: 35,
        h: 45,
        glassThicknessMm: 6,
        airGapCm: 2,
        substrateHeightCm: 3,
        substrateDisplacementFactor: 0.5,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('канал по умолчанию state, upsert не затирает привязку', () async {
      final lightId =
          await db.upsertLight(aqId, null, 'Свет', 10, '08:00', '20:00');
      var light = (await db.lightsOf(aqId)).single;
      expect(light.slsChannel, 'state');

      await db.updateLightSlsBinding(lightId, '0xabc', 'state_l2');
      await db.upsertLight(aqId, lightId, 'Свет', 12, '09:00', '21:00');
      light = (await db.lightsOf(aqId)).single;
      expect(light.slsDev, '0xabc');
      expect(light.slsChannel, 'state_l2');
    });

    test('старый бандл без sls-колонок не затирает привязку', () async {
      final lightId =
          await db.upsertLight(aqId, null, 'Свет', 10, '08:00', '20:00');
      await db.updateLightSlsBinding(lightId, '0xabc', 'state_l2');

      await db.mergeBundle({
        'aquarium_lights': [
          {
            'id': lightId,
            'aquarium_id': aqId,
            'light_type': 'Свет',
            'power_w': 10,
            'start_time': '08:00',
            'end_time': '20:00',
            'updated_at':
                DateTime.now().add(const Duration(days: 1)).toIso8601String(),
            'deleted': false,
          },
        ],
      });

      final light = (await db.lightsOf(aqId)).single;
      expect(light.slsDev, '0xabc');
      expect(light.slsChannel, 'state_l2');
    });
  });

  group('настройки умного дома аквариума', () {
    late AppDatabase db;
    late Aquarium aquarium;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final id = await db.createAquarium(
        name: 'Тест',
        volume: 100,
        l: 80,
        w: 35,
        h: 45,
        glassThicknessMm: 6,
        airGapCm: 2,
        substrateHeightCm: 3,
        substrateDisplacementFactor: 0.5,
      );
      await db.updateAquariumSmart(
        id,
        smartBackend: 'ha',
        haBaseUrl: 'http://ha.local:8123',
        haAccessToken: 'ha-token',
        haTempEntityId: 'sensor.temp',
        slsBaseUrl: 'http://sls.local',
        slsToken: 'sls-token',
        slsTempDev: '0xdef',
      );
      aquarium = (await db.getAquariumById(id))!;
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('поля неактивного бэкенда скрыты, данные сохраняются',
        (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        home: AquariumHaSettingsScreen(db: db, aquarium: aquarium),
      ));
      await tester.pumpAndSettle();

      // HA активен: его поля видны, поля SLS скрыты.
      expect(find.text('URL сервера (переопределение)'), findsOneWidget);
      expect(find.text('Адрес шлюза (переопределение)'), findsNothing);

      // Переключаемся на SLS.
      await tester.tap(find.text('SLS'));
      await tester.pumpAndSettle();
      expect(find.text('URL сервера (переопределение)'), findsNothing);
      expect(find.text('Адрес шлюза (переопределение)'), findsOneWidget);
      expect(find.text('Адрес датчика температуры'), findsOneWidget);

      // Сохраняем — данные обоих бэкендов на месте.
      await tester.tap(find.byTooltip('Сохранить'));
      await tester.pumpAndSettle();

      final saved = (await db.getAquariumById(aquarium.id))!;
      expect(saved.smartBackend, 'sls');
      expect(saved.haBaseUrl, 'http://ha.local:8123');
      expect(saved.haAccessToken, 'ha-token');
      expect(saved.haTempEntityId, 'sensor.temp');
      expect(saved.slsBaseUrl, 'http://sls.local');
      expect(saved.slsToken, 'sls-token');
      expect(saved.slsTempDev, '0xdef');
    });
  });

  group('логгер температуры и архив', () {
    Future<void> withRealHttp(Future<void> Function() body) async {
      final previous = io.HttpOverrides.current;
      io.HttpOverrides.global = null;
      try {
        await body();
      } finally {
        io.HttpOverrides.global = previous;
      }
    }

    test('parseCsv: валидные строки, битые пропускаются, сортировка', () {
      final points = SlsTemperatureArchive.parseCsv(
        '200,25.5\n100,24.0\nбитая строка\n300,abc\n\n',
      );
      expect(points.length, 2);
      expect(points[0].value, 24.0);
      expect(points[1].value, 25.5);
      expect(points[0].time.isBefore(points[1].time), isTrue);
    });

    test('архив: дедупликация точек и синхронизация с шлюза', () async {
      await withRealHttp(() async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final id = await db.createAquarium(
          name: 'Тест',
          volume: 100,
          l: 80,
          w: 35,
          h: 45,
          glassThicknessMm: 6,
          airGapCm: 2,
          substrateHeightCm: 3,
          substrateDisplacementFactor: 0.5,
        );
        final aq = (await db.getAquariumById(id))!;

        final t1 = DateTime(2026, 12, 20, 10, 0);
        final t2 = DateTime(2026, 12, 20, 10, 30);
        await db.mergeTemperatureReadings(id, [
          (time: t1, value: 25.0),
          (time: t1, value: 25.0), // дубль
          (time: t2, value: 25.4),
        ]);
        var rows = await db.temperatureReadingsFor(id);
        expect(rows.length, 2);

        // Буфер логгера на шлюзе.
        files['/int/${SlsService.loggerName(id)}.csv'] =
            '${t2.millisecondsSinceEpoch ~/ 1000},25.4\n'
            '${DateTime(2026, 12, 20, 11).millisecondsSinceEpoch ~/ 1000},25.8\n';
        final merged = await SlsTemperatureArchive.syncFromGateway(
            db, aq, baseUrl, 'tok');
        expect(merged, 2);
        rows = await db.temperatureReadingsFor(id);
        expect(rows.length, 3); // дубль t2 не добавился

        // Развёртывание логгера: файл скрипта + cron каждые 30 минут.
        final ok = await SlsService.deployLogger(baseUrl, 'tok', id, '0xdef');
        expect(ok, isTrue);
        final script = files['/int/${SlsService.loggerName(id)}.lua'];
        expect(script, contains('local dev = "0xdef"'));
        expect(script, contains('zigbee.value(dev, "temperature")'));
        expect(script, contains('524288')); // ротация
        expect(lastEvalCode, contains('scripts.addCron'));
        expect(lastEvalCode, contains('*/30 * * * *'));
      });
    });

    test('расписание света: cron из интервалов, снятие по пустому dev',
        () async {
      await withRealHttp(() async {
        final ok = await SlsService.applyLightSchedule(
          baseUrl,
          'tok',
          'light1',
          dev: '0xabc',
          intervals: [(start: '08:00', end: '20:30')],
        );
        expect(ok, isTrue);
        // Именной скрипт с таблицей «минута → действие».
        final script = files['/int/aq_light_light1.lua'];
        expect(script, contains('local dev = "0xabc"'));
        expect(script, contains('[480] = "ON"'));
        expect(script, contains('[1230] = "OFF"'));
        expect(lastEvalCode, contains('scripts.removeCron("aq_light_light1")'));
        expect(lastEvalCode, contains('scripts.addCron("aq_light_light1", "0 8 * * *")'));
        expect(lastEvalCode, contains('scripts.addCron("aq_light_light1", "30 20 * * *")'));
        expect(crons['aq_light_light1'], ['0 8 * * *', '30 20 * * *']);

        final cleared = await SlsService.applyLightSchedule(
          baseUrl,
          'tok',
          'light1',
          dev: '',
          intervals: const [],
        );
        expect(cleared, isTrue);
        expect(lastEvalCode, 'scripts.removeCron("aq_light_light1")');
        expect(crons.containsKey('aq_light_light1'), isFalse);
      });
    });

    test('расписание света: несколько диапазонов', () async {
      await withRealHttp(() async {
        final ok = await SlsService.applyLightSchedule(
          baseUrl,
          'tok',
          'light2',
          dev: '0xabc',
          intervals: [
            (start: '06:00', end: '09:00'),
            (start: '18:00', end: '23:30'),
          ],
          stateName: 'state_l2',
        );
        expect(ok, isTrue);
        final script = files['/int/aq_light_light2.lua'];
        expect(script, contains('local ch = "state_l2"'));
        expect(script, contains('[360] = "ON"')); // 06:00
        expect(script, contains('[540] = "OFF"')); // 09:00
        expect(script, contains('[1080] = "ON"')); // 18:00
        expect(script, contains('[1410] = "OFF"')); // 23:30
        expect(crons['aq_light_light2'],
            ['0 18 * * *', '0 6 * * *', '0 9 * * *', '30 23 * * *']);
      });
    });
  });

  group('экран освещения: сохранение без изменений', () {
    Future<void> withRealHttp(Future<void> Function() body) async {
      final previous = io.HttpOverrides.current;
      io.HttpOverrides.global = null;
      try {
        await body();
      } finally {
        io.HttpOverrides.global = previous;
      }
    }

    testWidgets('cron не перезаписывается, если расписание не менялось',
        (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await withRealHttp(() async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final id = await db.createAquarium(
          name: 'Тест',
          volume: 100,
          l: 80,
          w: 35,
          h: 45,
          glassThicknessMm: 6,
          airGapCm: 2,
          substrateHeightCm: 3,
          substrateDisplacementFactor: 0.5,
        );
        await db.updateAquariumSmart(
          id,
          smartBackend: 'sls',
          slsBaseUrl: baseUrl,
          slsToken: 'tok',
        );
        final aq = (await db.getAquariumById(id))!;
        final lightId =
            await db.upsertLight(id, null, 'Свет', 10, '08:00', '20:00');
        await db.updateLightSlsBinding(lightId, '0xabc', 'state');

        // Зашёл посмотреть и сохранил без изменений — шлюз не трогаем.
        // Экран открываем push'ом: после сохранения он делает pop.
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
        );
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);

        nav.push(MaterialPageRoute(
          builder: (_) => AquariumLightsScreen(db: db, aquarium: aq),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Сохранить'));
        await tester.pumpAndSettle();
        expect(lastEvalCode, isNull);

        // Изменил адрес устройства — расписание применилось.
        nav.push(MaterialPageRoute(
          builder: (_) => AquariumLightsScreen(db: db, aquarium: aq),
        ));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Адрес устройства SLS'),
          '0xnew',
        );
        await tester.pumpAndSettle();
        // Реальный HTTP к фейковому шлюзу — только в runAsync.
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Сохранить'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle();
        expect(lastEvalCode, contains('scripts.addCron'));
        // Адрес устройства теперь в файле скрипта, а не в cron-команде.
        expect(files.values.any((c) => c.contains('local dev = "0xnew"')), isTrue);
      });

      // Догоняем таймауты автозапроса сигнала (10 с),
      // чтобы не осталось висящих таймеров.
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
    });
  });
}
