// lib/main.dart
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'database/app_database.dart';
import 'services/auto_sync_service.dart';
import 'services/encyclopedia_service.dart';
import 'services/hydrobiont_filter_service.dart';
import 'services/json_import_handler.dart';
import 'services/notification_scheduler.dart';
import 'services/notification_service.dart';
import 'services/screen_profile_service.dart';
import 'services/test_visibility_service.dart';
import 'services/theme_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Обе системные панели всегда видимы: статус-бар и навигация.
  await SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: SystemUiOverlay.values,
  );

  final db = AppDatabase();
  final navigatorKey = GlobalKey<NavigatorState>();

  // Тема оформления
  final themeService = ThemeService();
  try {
    await themeService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации темы: $e');
  }

  // Видимость типов тестов
  final testVisibilityService = TestVisibilityService();
  try {
    await testVisibilityService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации видимости тестов: $e');
  }

  // Тип экрана для цветовых таблиц тестов UHE (IPS / AMOLED)
  final screenProfileService = ScreenProfileService();
  try {
    await screenProfileService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации профиля экрана: $e');
  }

  // Фильтр типов обитателей для сводки населения
  final hydrobiontFilterService = HydrobiontFilterService();
  try {
    await hydrobiontFilterService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации фильтра обитателей: $e');
  }

  // Справочник: записи из JSON-файлов assets/encyclopedia
  final encyclopediaService = EncyclopediaService();
  try {
    await encyclopediaService.load();
  } catch (e) {
    debugPrint('Ошибка загрузки Справочника: $e');
  }

  // Независимый фильтр типов для Справочника
  final encyclopediaFilterService = EncyclopediaFilterService();
  try {
    await encyclopediaFilterService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации фильтра Справочника: $e');
  }

  // Напоминания (подмены, тесты): настройки и расчёт дат
  final notificationService = NotificationService(db);
  try {
    await notificationService.init();
  } catch (e) {
    debugPrint('Ошибка инициализации уведомлений: $e');
  }

  // Планировщик локальных напоминаний (создаётся до runApp, чтобы
  // быть доступным через Provider экрану настроек уведомлений).
  final notificationScheduler = NotificationScheduler(
    service: notificationService,
    db: db,
    navigatorKey: navigatorKey,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(value: themeService),
        ChangeNotifierProvider<TestVisibilityService>.value(
          value: testVisibilityService,
        ),
        ChangeNotifierProvider<ScreenProfileService>.value(
          value: screenProfileService,
        ),
        ChangeNotifierProvider<HydrobiontFilterService>.value(
          value: hydrobiontFilterService,
        ),
        ChangeNotifierProvider<EncyclopediaService>.value(
          value: encyclopediaService,
        ),
        ChangeNotifierProvider<EncyclopediaFilterService>.value(
          value: encyclopediaFilterService,
        ),
        ChangeNotifierProvider<NotificationService>.value(
          value: notificationService,
        ),
        Provider<NotificationScheduler>.value(value: notificationScheduler),
        Provider<AppDatabase>.value(value: db),
      ],
      child: AquariumApp(
        db: db,
        navigatorKey: navigatorKey,
      ),
    ),
  );

  // Обработчик импорта JSON из внешних приложений
  JsonImportHandler(db: db, navigatorKey: navigatorKey).start();

  // Запуск планировщика напоминаний (после runApp — нужен navigator).
  unawaited(notificationScheduler.init());

  // Автоматическая синхронизация (если сервер настроен в настройках)
  unawaited(AutoSyncService.instance.init(db));
}