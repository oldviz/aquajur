import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/notification_settings_screen.dart';
import 'package:aquarium_journal/services/notification_scheduler.dart';
import 'package:aquarium_journal/services/notification_service.dart';

void main() {
  late AppDatabase db;
  late NotificationService service;
  late NotificationScheduler scheduler;
  final navigatorKey = GlobalKey<NavigatorState>();
  var alarms = 0;

  const pluginChannel = MethodChannel('dexterous.com/flutter/local_notifications');
  const tzChannel = MethodChannel('flutter_timezone');

  setUp(() async {
    // В тестах плагин не регистрируется сам — задаём Android-реализацию.
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
    SharedPreferences.setMockInitialValues({'notif_global_enabled': true});
    db = AppDatabase(NativeDatabase.memory());
    service = NotificationService(db);
    await service.init();
    scheduler = NotificationScheduler(
      service: service,
      db: db,
      navigatorKey: navigatorKey,
    );

    // Мок плагина: считаем «зарегистрированные» будильники так же,
    // как это делает система — cancelAll снимает, zonedSchedule ставит.
    alarms = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, (call) async {
      switch (call.method) {
        case 'initialize':
          return true;
        case 'getNotificationAppLaunchDetails':
          return {'notificationLaunchedApp': false};
        case 'createNotificationChannel':
          return null;
        case 'cancelAll':
          alarms = 0;
          return null;
        case 'zonedSchedule':
          alarms++;
          return null;
        case 'pendingNotificationRequests':
          return [
            for (var i = 0; i < alarms; i++)
              {'id': i, 'title': 't', 'body': 'b', 'payload': null},
          ];
        case 'requestNotificationsPermission':
        case 'requestExactAlarmsPermission':
        case 'canScheduleExactNotifications':
          return true;
        default:
          return null;
      }
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tzChannel, (call) async => 'Europe/Moscow');
  });

  tearDown(() async {
    scheduler.dispose();
    service.dispose();
    await db.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tzChannel, null);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('счётчик будильников обновляется без перезахода на экран',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await db.createAquarium(
      name: 'Мой аквариум',
      volume: 250,
      l: 100,
      w: 40,
      h: 50,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );

    await scheduler.init();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<NotificationService>.value(value: service),
        Provider<NotificationScheduler>.value(value: scheduler),
        Provider<AppDatabase>.value(value: db),
      ],
      child: MaterialApp(home: NotificationSettingsScreen(db: db)),
    ));
    await settle(tester);

    // Будильники зарегистрированы (правила по умолчанию на будущие даты).
    expect(find.text('Будильников зарегистрировано в системе: 0'), findsNothing);
    expect(
      find.textContaining('Будильников зарегистрировано в системе:'),
      findsOneWidget,
    );

    // Выключаем уведомления аквариума — счётчик должен обновиться сам.
    final aqSwitch = find.descendant(
      of: find.widgetWithText(ListTile, 'Мой аквариум'),
      matching: find.byType(Switch),
    );
    await tester.tap(aqSwitch);
    await settle(tester);
    await settle(tester);

    expect(find.text('Будильников зарегистрировано в системе: 0'), findsOneWidget);

    await unmount(tester);
  });
}
