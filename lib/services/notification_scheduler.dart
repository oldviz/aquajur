// lib/services/notification_scheduler.dart
import 'dart:async';
import 'package:drift/drift.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../core/notifications.dart';
import '../database/app_database.dart';
import '../screens/aquarium_detail_screen.dart';
import 'notification_service.dart';
import 'reminder_engine.dart';

/// Планирует локальные напоминания по рассчитанным датам.
/// Ежедневный повтор обеспечивается matchDateTimeComponents.time:
/// первое срабатывание в день срока, далее каждый день, пока событие
/// не сделано (перепланирование при изменении данных снимает повтор).
class NotificationScheduler {
  final NotificationService service;
  final AppDatabase db;
  final GlobalKey<NavigatorState> navigatorKey;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const _channelId = 'reminders';
  static const _channelName = 'Напоминания';

  StreamSubscription<Set<TableUpdate>>? _dbSub;
  Timer? _debounce;
  bool _initialized = false;

  NotificationScheduler({
    required this.service,
    required this.db,
    required this.navigatorKey,
  });

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final local = (await FlutterTimezone.getLocalTimezone()).identifier;
      tz.setLocalLocation(tz.getLocation(local));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: _onTap,
    );

    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'Напоминания о подменах воды и тестах',
          importance: Importance.defaultImportance,
        ));

    _initialized = true;

    // Перепланирование при изменении данных (подмены, тесты, правила…).
    _dbSub = db.tableUpdates(TableUpdateQuery.onAllTables({
      db.maintenanceRecords,
      db.waterTests,
      db.fertilizerApplications,
      db.notificationRules,
      db.aquariums,
    })).listen((_) => _debouncedReschedule());

    service.addListener(_debouncedReschedule);

    // Запуск приложения тапом по уведомлению.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final payload = launch!.notificationResponse?.payload;
      if (payload != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openAquarium(payload));
      }
    }

    if (service.globalEnabled) {
      await requestPermissions();
    }
    await reschedule();
  }

  Future<void> requestPermissions() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    // Разрешение на точные будильники (Android 12+): без него система
    // может откладывать напоминания. На 13+ с USE_EXACT_ALARM выдаётся
    // автоматически, на 12 откроется системный экран настройки.
    await android?.requestExactAlarmsPermission();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await ios?.requestPermissions(alert: true, badge: true, sound: true);
  }

  /// Немедленное тестовое уведомление — проверить разрешения, канал
  /// и шторку, не дожидаясь срока напоминания.
  Future<void> sendTestNotification() async {
    await requestPermissions();
    await _plugin.show(
      id: 0,
      title: 'Тестовое уведомление',
      body: 'Если вы это видите — уведомления работают.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Напоминания о подменах воды и тестах',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  void _debouncedReschedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => reschedule());
  }

  /// Сколько будильников реально зарегистрировано в системе сейчас.
  /// Диагностика: если >0, но уведомления не приходят — их глушит
  /// система (MIUI и т.п.); если 0 — планирование не сработало.
  Future<int> pendingAlarmCount() async {
    final pending = await _plugin.pendingNotificationRequests();
    return pending.length;
  }

  /// Часовой пояс, в котором планировщик ставит будильники.
  String get timezoneName {
    try {
      return tz.local.name;
    } catch (_) {
      return 'не инициализирован';
    }
  }

  /// Тестовый будильник через 1 минуту: БЕЗ группы и БЕЗ повтора.
  /// Изолирует базовое планирование от группировки/повтора.
  Future<void> scheduleTestAlarm() async {
    await requestPermissions();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact = await android?.canScheduleExactNotifications() ?? false;
    final when = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 1));
    await _plugin.zonedSchedule(
      id: 1,
      title: 'Тест будильника',
      body: 'Сработал через 1 минуту (${when.hour}:${when.minute.toString().padLeft(2, '0')}, ${tz.local.name}).',
      scheduledDate: when,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Напоминания о подменах воды и тестах',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: canExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Отменяет все запланированные и ставит заново по текущим данным.
  Future<void> reschedule() async {
    if (!_initialized) return;
    await _plugin.cancelAll();
    if (!service.globalEnabled) return;

    final dues = await service.computeDueReminders();
    if (dues.isEmpty) return;

    final hour = service.hour;
    final minute = service.minute;
    final now = tz.TZDateTime.now(tz.local);

    // Точные будильники гарантируют срабатывание в заданное время;
    // неточные система может отложить (Doze). Если разрешение на
    // точные не выдано — запасной неточный режим.
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact = await android?.canScheduleExactNotifications() ?? false;
    final mode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    final byAquarium = <String, List<ReminderDue>>{};
    for (final d in dues) {
      byAquarium.putIfAbsent(d.aquariumId, () => []).add(d);
    }

    for (final entry in byAquarium.entries) {
      final aqId = entry.key;
      final list = entry.value;
      tz.TZDateTime? earliest;

      for (final d in list) {
        final when = _nextOccurrence(d.dueDate, hour, minute, now);
        if (earliest == null || when.isBefore(earliest)) earliest = when;
        await _plugin.zonedSchedule(
          id: _idFor('${d.aquariumId}|${d.ruleId}|${d.target}|${d.label}'),
          title: _title(d),
          body: _body(d),
          scheduledDate: when,
          notificationDetails: _details(aqId, summary: false),
          androidScheduleMode: mode,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: aqId,
        );
      }

      // Сводка группы аквариума — в момент ближайшего напоминания.
      await _plugin.zonedSchedule(
        id: _idFor('summary|$aqId'),
        title: 'Напоминания по аквариуму',
        body: '${list.first.aquariumName}: ${_summaryText(list)}',
        scheduledDate: earliest!,
        notificationDetails: _details(aqId, summary: true),
        androidScheduleMode: mode,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: aqId,
      );
    }
  }

  tz.TZDateTime _nextOccurrence(
      DateTime due, int hour, int minute, tz.TZDateTime now) {
    final occ = nextReminderOccurrence(due, hour, minute, now);
    return tz.TZDateTime.from(occ, tz.local);
  }

  NotificationDetails _details(String groupKey, {required bool summary}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Напоминания о подменах воды и тестах',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        groupKey: groupKey,
        setAsGroupSummary: summary,
        groupAlertBehavior:
            summary ? GroupAlertBehavior.summary : GroupAlertBehavior.children,
        styleInformation: const BigTextStyleInformation(''),
      ),
      iOS: DarwinNotificationDetails(threadIdentifier: groupKey),
    );
  }

  String _title(ReminderDue d) {
    switch (d.category) {
      case NotificationCategory.maintenance:
        return d.target == kWaterChangeType
            ? 'Пора сделать подмену воды'
            : 'Пора: ${d.label}';
      case NotificationCategory.tests:
        return d.target == NotificationTarget.group
            ? 'Пора сделать тесты воды'
            : 'Пора сделать тест: ${d.label}';
      case NotificationCategory.fertilizers:
        return 'Пора внести удобрения';
      default:
        return 'Напоминание';
    }
  }

  String _body(ReminderDue d) {
    final buffer = StringBuffer(d.aquariumName);
    if (d.category == NotificationCategory.maintenance &&
        d.target == kWaterChangeType &&
        d.replacedPercent != null) {
      buffer.write(' — заменено ${d.replacedPercent!.round()}% воды');
    }
    return buffer.toString();
  }

  String _summaryText(List<ReminderDue> list) {
    final labels = list.map((d) => d.label).toSet().join(', ');
    return labels;
  }

  /// Стабильный положительный id из строки (FNV-1a).
  int _idFor(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  void _onTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null) _openAquarium(payload);
  }

  Future<void> _openAquarium(String id) async {
    final aquarium = await db.getAquariumById(id);
    if (aquarium == null) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute(
      builder: (_) => AquariumDetailScreen(db: db, aquarium: aquarium),
    ));
  }

  void dispose() {
    _debounce?.cancel();
    _dbSub?.cancel();
    service.removeListener(_debouncedReschedule);
  }
}