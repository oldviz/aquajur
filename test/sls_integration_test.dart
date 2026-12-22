import 'dart:convert';
import 'dart:io' as io;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/aquarium_ha_settings_screen.dart';
import 'package:aquarium_journal/services/sls_service.dart';

void main() {
  late io.HttpServer server;
  late String baseUrl;
  String? lastSetStateValue;

  setUp(() async {
    lastSetStateValue = null;
    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final q = req.uri.queryParameters;
      Map<String, dynamic> body;
      if (q['token'] != 'tok') {
        body = {'success': false};
      } else if (req.uri.path == '/api/zigbee/devices') {
        body = {
          'success': true,
          'result': [
            {
              'ieeeAddr': '0xdef',
              'friendlyName': 'Датчик',
              'modelId': 'SNZB-02',
            },
            {
              'ieeeAddr': '0xabc',
              'friendlyName': 'Лампа',
              'modelId': 'TS0001',
            },
          ],
        };
      } else if (req.uri.path == '/api/zigbee') {
        switch (q['action']) {
          case 'getStateValue':
            body = {
              'success': true,
              'result': q['name'] == 'temperature' ? 25.3 : 'ON',
            };
          case 'setState':
            lastSetStateValue = q['value'];
            body = {'success': true, 'result': {}};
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
}
