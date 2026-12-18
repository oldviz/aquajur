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
import '../screens/knowledge_base_screen.dart';
import 'notification_service.dart';
import 'reminder_engine.dart';

/// Планирует локальные напоминания по рассчитанным датам.
/// Просроченные напоминания повторяются ежедневно
/// (matchDateTimeComponents.time), пока событие не сделано.
/// Ещё не наступившие ставятся одноразовыми будильниками на день
/// срока и несколько дней вперёд: с matchDateTimeComponents плагин
/// игнорирует переданную дату и начинает повтор с ближайшего времени
/// суток, поэтому для будущих дат он не используется. Перепланирование
/// при изменении данных/настроек и при возвращении в приложение
/// снимает неактуальные будильники.
class NotificationScheduler {
  final NotificationService service;
  final AppDatabase db;
  final GlobalKey<NavigatorState> navigatorKey;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const _channelId = 'reminders';
  static const _channelName = 'Напоминания';

  /// Сколько дней вперёд (начиная с дня срока) ставятся одноразовые
  /// будильники будущего напоминания, чтобы ежедневный повтор шёл,
  /// даже если приложение не открывают. Открытие приложения продлевает
  /// окно перепланированием.
  static const int _preArmDays = 7;

  /// Счётчик завершённых перепланирований. Экран настроек обновляет по
  /// нему диагностику (число будильников): иначе она читается в момент
  /// отмены будильников и застаивается на нуле до перезахода на экран.
  final ValueNotifier<int> scheduleRevision = ValueNotifier<int>(0);

  StreamSubscription<Set<TableUpdate>>? _dbSub;
  Timer? _debounce;
  AppLifecycleListener? _lifecycle;
  bool _initialized = false;
  bool _rescheduling = false;
  bool _rescheduleAgain = false;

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
      db.supplies,
    })).listen((_) => _debouncedReschedule());

    // Настройки (тумблеры, время) применяем сразу, без debounce:
    // выключение уведомлений должно снимать будильники немедленно.
    service.addListener(_onSettingsChanged);

    // Возврат в приложение пересчитывает расписание: снимает будильники,
    // оставшиеся с прошлого запуска (например, процесс убили до debounce).
    _lifecycle = AppLifecycleListener(onResume: () => reschedule());

    // Запуск приложения тапом по уведомлению.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final payload = launch!.notificationResponse?.payload;
      if (payload != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openPayload(payload));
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

  void _onSettingsChanged() {
    reschedule();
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
  /// Повторный вызов во время выполнения не теряется: расписание
  /// пересчитывается ещё раз после завершения текущего.
  Future<void> reschedule() async {
    if (!_initialized) return;
    if (_rescheduling) {
      _rescheduleAgain = true;
      return;
    }
    _rescheduling = true;
    try {
      do {
        _rescheduleAgain = false;
        await _rescheduleOnce();
      } while (_rescheduleAgain);
      scheduleRevision.value++;
    } finally {
      _rescheduling = false;
    }
  }

  Future<void> _rescheduleOnce() async {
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
      var anyOverdue = false;
      final summaryDays = <DateTime>{};

      for (final d in list) {
        final when = _nextOccurrence(d.dueDate, hour, minute, now);
        if (earliest == null || when.isBefore(earliest)) earliest = when;
        final key = '${d.aquariumId}|${d.ruleId}|${d.target}|${d.label}';
        final title = _title(d);
        final body = _body(d);

        if (!d.dueDate.isAfter(now)) {
          // Срок уже наступил: ежедневный повтор, пока событие не
          // сделано. Плагин ставит такой будильник на ближайшее
          // время суток и сам продлевает его каждый день.
          anyOverdue = true;
          await _plugin.zonedSchedule(
            id: _idFor(key),
            title: title,
            body: body,
            scheduledDate: when,
            notificationDetails: _details(aqId, summary: false),
            androidScheduleMode: mode,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: aqId,
          );
        } else {
          // Срок ещё не наступил: одноразовые будильники на день срока
          // и следующие дни. matchDateTimeComponents здесь нельзя —
          // плагин проигнорировал бы дату и начал повтор с сегодня.
          for (var i = 0; i < _preArmDays; i++) {
            final day = when.add(Duration(days: i));
            summaryDays.add(DateTime(day.year, day.month, day.day));
            await _plugin.zonedSchedule(
              id: _idFor('$key|d$i'),
              title: title,
              body: body,
              scheduledDate: day,
              notificationDetails: _details(aqId, summary: false),
              androidScheduleMode: mode,
              payload: aqId,
            );
          }
        }
      }

      // Сводка группы нужна только когда напоминаний несколько:
      // для одного уведомления она лишь удваивает число будильников.
      if (list.length > 1) {
        final summaryTitle = 'Напоминания по аквариуму';
        final summaryBody = '${list.first.aquariumName}: ${_summaryText(list)}';
        if (anyOverdue) {
          await _plugin.zonedSchedule(
            id: _idFor('summary|$aqId'),
            title: summaryTitle,
            body: summaryBody,
            scheduledDate: earliest!,
            notificationDetails: _details(aqId, summary: true),
            androidScheduleMode: mode,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: aqId,
          );
        } else {
          for (final day in summaryDays) {
            await _plugin.zonedSchedule(
              id: _idFor('summary|$aqId|${day.toIso8601String()}'),
              title: summaryTitle,
              body: summaryBody,
              scheduledDate: tz.TZDateTime(
                  tz.local, day.year, day.month, day.day, hour, minute),
              notificationDetails: _details(aqId, summary: true),
              androidScheduleMode: mode,
              payload: aqId,
            );
          }
        }
      }
    }

    // Запасы: сроки годности. Глобальная группа (не по аквариумам).
    // Предупреждения за 30/7 дней — одноразовые будильники (ставятся
    // заранее, чтобы сработать даже при закрытом приложении; отметка
    // в настройках защищает от повтора). Истёкший срок — ежедневный
    // повтор, пока запись активна.
    final supplyDues = await service.computeSupplyReminders();
    if (supplyDues.isNotEmpty) {
      const groupKey = 'supplies';
      tz.TZDateTime? earliest;
      var anyOverdue = false;
      final summaryDays = <DateTime>{};
      var scheduledCount = 0;

      for (final d in supplyDues) {
        final key = 'supply|${d.supplyId}|${d.offsetDays}';
        final title = d.offsetDays == 0
            ? 'Срок годности истёк'
            : 'Скоро истекает срок годности';
        final body = d.offsetDays == 0
            ? '${d.name} · ${d.type}'
            : '${d.name} — осталось ${d.offsetDays} дн';

        if (d.offsetDays == 0) {
          final when = _nextOccurrence(d.anchor, hour, minute, now);
          if (earliest == null || when.isBefore(earliest)) earliest = when;
          if (!d.anchor.isAfter(now)) {
            anyOverdue = true;
            await _plugin.zonedSchedule(
              id: _idFor(key),
              title: title,
              body: body,
              scheduledDate: when,
              notificationDetails: _details(groupKey, summary: false),
              androidScheduleMode: mode,
              matchDateTimeComponents: DateTimeComponents.time,
              payload: groupKey,
            );
          } else {
            for (var i = 0; i < _preArmDays; i++) {
              final day = when.add(Duration(days: i));
              summaryDays.add(DateTime(day.year, day.month, day.day));
              await _plugin.zonedSchedule(
                id: _idFor('$key|d$i'),
                title: title,
                body: body,
                scheduledDate: day,
                notificationDetails: _details(groupKey, summary: false),
                androidScheduleMode: mode,
                payload: groupKey,
              );
            }
          }
          scheduledCount++;
        } else {
          final mark = await service.supplyFireMark(
              d.supplyId, d.offsetDays, d.anchor);
          final target = mark != null
              ? tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, mark)
              : _nextOccurrence(d.anchor, hour, minute, now);
          if (!target.isAfter(now)) continue; // уже доставлено
          if (earliest == null || target.isBefore(earliest)) {
            earliest = target;
          }
          summaryDays.add(DateTime(target.year, target.month, target.day));
          await _plugin.zonedSchedule(
            id: _idFor(key),
            title: title,
            body: body,
            scheduledDate: target,
            notificationDetails: _details(groupKey, summary: false),
            androidScheduleMode: mode,
            payload: groupKey,
          );
          await service.setSupplyFireMark(
              d.supplyId, d.offsetDays, d.anchor, target.millisecondsSinceEpoch);
          scheduledCount++;
        }
      }

      if (scheduledCount > 1) {
        final summaryTitle = 'Запасы: сроки годности';
        final summaryBody = supplyDues.map((d) => d.name).toSet().join(', ');
        if (anyOverdue) {
          await _plugin.zonedSchedule(
            id: _idFor('summary|$groupKey'),
            title: summaryTitle,
            body: summaryBody,
            scheduledDate: earliest!,
            notificationDetails: _details(groupKey, summary: true),
            androidScheduleMode: mode,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: groupKey,
          );
        } else {
          for (final day in summaryDays) {
            await _plugin.zonedSchedule(
              id: _idFor('summary|$groupKey|${day.toIso8601String()}'),
              title: summaryTitle,
              body: summaryBody,
              scheduledDate: tz.TZDateTime(
                  tz.local, day.year, day.month, day.day, hour, minute),
              notificationDetails: _details(groupKey, summary: true),
              androidScheduleMode: mode,
              payload: groupKey,
            );
          }
        }
      }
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
    if (payload != null) _openPayload(payload);
  }

  void _openPayload(String payload) {
    if (payload == 'supplies') {
      _openKnowledgeBase();
    } else {
      _openAquarium(payload);
    }
  }

  /// Тап по напоминанию о сроке годности — экран «База знаний»,
  /// вкладка «Запасы».
  void _openKnowledgeBase() {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute(
      builder: (_) => KnowledgeBaseScreen(db: db, initialTab: 1),
    ));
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
    _lifecycle?.dispose();
    scheduleRevision.dispose();
    service.removeListener(_onSettingsChanged);
  }
}