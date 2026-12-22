import 'dart:convert';
import 'dart:io' as io;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/ha_global_settings_screen.dart';
import 'package:aquarium_journal/services/smart_home_log.dart';
import 'package:aquarium_journal/services/smart_home_status.dart';

void main() {
  late io.HttpServer server;
  late String baseUrl;
  var slsInfoRaw = false;
  var slsRejectToken = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    slsInfoRaw = false;
    slsRejectToken = false;
    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final q = req.uri.queryParameters;
      if (req.uri.path == '/api/') {
        // Home Assistant: валидный Bearer-токен.
        final auth = req.headers.value('authorization');
        if (auth == 'Bearer tok') {
          req.response
            ..statusCode = 200
            ..headers.contentType = io.ContentType.json
            ..write(jsonEncode({'message': 'API running.'}));
        } else {
          req.response.statusCode = 401;
        }
      } else if (req.uri.path == '/api/info') {
        // SLS: режимы ответа для разных сценариев.
        final Map<String, dynamic> body;
        if (slsInfoRaw) {
          body = {'version': '2026.01.01', 'freeMem': 12345};
        } else if (slsRejectToken) {
          body = q.containsKey('token')
              ? {'success': false}
              : {'success': true};
        } else {
          body = q['token'] == 'tok'
              ? {'success': true}
              : {'success': false};
        }
        req.response
          ..statusCode = 200
          ..headers.contentType = io.ContentType.json
          ..write(jsonEncode(body));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  // flutter_test подменяет HttpClient заглушкой — снимаем override.
  Future<void> withRealHttp(Future<void> Function() body) async {
    final previous = io.HttpOverrides.current;
    io.HttpOverrides.global = null;
    try {
      await body();
    } finally {
      io.HttpOverrides.global = previous;
    }
  }

  group('проверки связи', () {
    test('HA: успех, ошибка авторизации, нет связи, не настроено', () async {
      await withRealHttp(() async {
        expect(await SmartHomeStatus.checkHa(baseUrl, 'tok'),
            SmartConnectionStatus.ok);
        expect(await SmartHomeStatus.checkHa(baseUrl, 'bad'),
            SmartConnectionStatus.authError);
        expect(
          await SmartHomeStatus.checkHa('http://127.0.0.1:1', 'tok'),
          SmartConnectionStatus.offline,
        );
        expect(await SmartHomeStatus.checkHa(null, null),
            SmartConnectionStatus.notConfigured);
      });
    });

    test('SLS: успех, ошибка авторизации, нет связи, не настроено', () async {
      await withRealHttp(() async {
        expect(await SmartHomeStatus.checkSls(baseUrl, 'tok'),
            SmartConnectionStatus.ok);
        expect(await SmartHomeStatus.checkSls(baseUrl, 'bad'),
            SmartConnectionStatus.authError);
        expect(
          await SmartHomeStatus.checkSls('http://127.0.0.1:1', 'tok'),
          SmartConnectionStatus.offline,
        );
        expect(await SmartHomeStatus.checkSls('', ''),
            SmartConnectionStatus.notConfigured);
      });
    });

    test('SLS: ответ без обёртки success — это связь, не ошибка токена',
        () async {
      slsInfoRaw = true;
      await withRealHttp(() async {
        expect(await SmartHomeStatus.checkSls(baseUrl, 'tok'),
            SmartConnectionStatus.ok);
      });
    });

    test('SLS: отказ с токеном, но без токена проходит — связь есть',
        () async {
      slsRejectToken = true;
      await withRealHttp(() async {
        expect(await SmartHomeStatus.checkSls(baseUrl, 'любой'),
            SmartConnectionStatus.ok);
        final entries = await SmartHomeLog.entries();
        expect(entries.first.message, contains('не требует токен'));
      });
    });

    test('журнал: записи проверок и очистка', () async {
      await withRealHttp(() async {
        await SmartHomeStatus.checkHa(baseUrl, 'tok');
        await SmartHomeStatus.checkSls(baseUrl, 'bad');
        final entries = await SmartHomeLog.entries();
        expect(entries.length, 2);
        // Свежие записи сверху.
        expect(entries[0].backend, 'SLS');
        expect(entries[0].status, 'authError');
        expect(entries[1].backend, 'HA');
        expect(entries[1].status, 'ok');

        await SmartHomeLog.clear();
        expect(await SmartHomeLog.entries(), isEmpty);
      });
    });
  });

  group('экран настроек умного дома', () {
    testWidgets('индикаторы связи и журнал открываются', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setMeta('haBaseUrl', baseUrl);
      await db.setMeta('haToken', 'tok');
      await db.setMeta('slsBaseUrl', baseUrl);
      await db.setMeta('slsToken', 'tok');

      // Реальный HTTP вместо заглушки flutter_test.
      final previous = io.HttpOverrides.current;
      io.HttpOverrides.global = null;
      addTearDown(() => io.HttpOverrides.global = previous);

      await tester.pumpWidget(MaterialApp(
        home: HaGlobalSettingsScreen(db: db),
      ));
      await tester.pumpAndSettle();

      // Повторные проверки кнопками — в реальной async-зоне.
      await tester.runAsync(() async {
        final buttons = find.byTooltip('Проверить связь');
        await tester.tap(buttons.first);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.tap(buttons.last);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      // Оба сервера доступны — два зелёных индикатора.
      expect(find.byTooltip('Связь есть'), findsNWidgets(2));

      // Журнал открывается и содержит записи обеих проверок.
      await tester.tap(find.byTooltip('Журнал подключений'));
      await tester.pumpAndSettle();
      expect(find.text('HA · Успешно'), findsOneWidget);
      expect(find.text('SLS · Успешно'), findsOneWidget);

      // Догоняем таймауты автопроверки из initState (8 с),
      // чтобы не осталось висящих таймеров.
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
    });
  });
}
