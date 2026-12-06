import 'package:drift/native.dart';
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    service = NotificationService(db);
    await service.init();
    scheduler = NotificationScheduler(
      service: service,
      db: db,
      navigatorKey: navigatorKey,
    );
  });

  tearDown(() async {
    scheduler.dispose();
    service.dispose();
    await db.close();
  });

  Future<String> makeAquarium() => db.createAquarium(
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

  Widget wrap(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<NotificationService>.value(value: service),
        Provider<NotificationScheduler>.value(value: scheduler),
        Provider<AppDatabase>.value(value: db),
      ],
      child: MaterialApp(home: child),
    );
  }

  // drift watch-потоки при отмене ставят zero-timer; размонтируем
  // дерево и прокручиваем кадр, чтобы он сработал до конца теста.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('умолчания и аквариум отображаются', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await makeAquarium();
    await tester.pumpWidget(wrap(NotificationSettingsScreen(db: db)));
    await settle(tester);

    expect(find.text('Уведомления включены'), findsOneWidget);
    expect(find.text('По умолчанию (для всех аквариумов)'), findsOneWidget);
    expect(find.text('Подмена воды'), findsOneWidget);
    expect(find.text('Тесты (любой)'), findsOneWidget);
    expect(find.text('Мой аквариум'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('добавление правила через редактор сохраняет его',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(NotificationSettingsScreen(db: db)));
    await settle(tester);

    final before = (await db.globalRules()).length;

    await tester.tap(find.text('Добавить правило'));
    await settle(tester);
    expect(find.text('Новое правило'), findsOneWidget);

    // Прокручиваем содержимое шторки вверх, чтобы кнопка стала видна.
    await tester.drag(find.text('Новое правило'), const Offset(0, -700));
    await tester.pump();
    await tester.tap(find.text('Сохранить'), warnIfMissed: false);
    await settle(tester);

    final after = await db.globalRules();
    expect(after.length, before + 1);
    expect(after.any((r) => r.intervalDays == 7), isTrue);

    await unmount(tester);
  });

  testWidgets('экран аквариума показывает итоговые правила', (tester) async {
    final aid = await makeAquarium();
    final aq = await db.getAquariumById(aid);
    await tester.pumpWidget(
      wrap(AquariumNotificationScreen(db: db, aquarium: aq!)),
    );
    await settle(tester);

    expect(find.text('Уведомления для аквариума'), findsOneWidget);
    expect(find.text('Подмена воды'), findsOneWidget);
    expect(find.text('Тесты (любой)'), findsOneWidget);

    await unmount(tester);
  });
}