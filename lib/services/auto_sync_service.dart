// lib/services/auto_sync_service.dart
import 'dart:async';
import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter/widgets.dart';
import '../database/app_database.dart';
import '../sync/sync_provider.dart';
import 'sync_log_service.dart';
import '../services/ui_refresh_signal.dart';

/// Автоматическая синхронизация:
/// - любое изменение данных в БД -> push на сервер через 2 сек (debounce);
/// - каждые 5 сек опрос ревизии сервера -> если изменилась, pull + слияние;
/// - при возвращении приложения из фона -> немедленная синхронизация;
/// - настройки (URL/токен) подхватываются из sync_meta автоматически.
class AutoSyncService extends ChangeNotifier {
  static final AutoSyncService instance = AutoSyncService._internal();
  factory AutoSyncService() => instance;
  AutoSyncService._internal();

  static const _pollInterval = Duration(seconds: 5);
  static const _pushDebounce = Duration(seconds: 2);

  AppDatabase? _db;
  StreamSubscription<Set<TableUpdate>>? _tableSub;
  AppLifecycleListener? _lifecycle;
  Timer? _pollTimer;
  Timer? _debounce;

  String? _url;
  String? _token;
  String? _deviceId;

  int _lastRemoteRev = -1;
  bool _dirty = true;
  bool _syncing = false;

  DateTime? lastSyncAt;
  String? lastError;

  bool get isConfigured =>
      (_url ?? '').isNotEmpty && (_token ?? '').isNotEmpty;

  Future<void> init(AppDatabase db) async {
    if (_db != null) return;
    _db = db;

    _deviceId = await db.deviceId();
    await _reloadSettings();
    _lastRemoteRev =
        int.tryParse(await db.getMeta('syncRemoteRev') ?? '') ?? -1;

    // Drift уведомляет о любой записи в таблицы — это и есть триггер автосинка.
    _tableSub = db.tableUpdates().listen(_onTablesChanged);

    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(syncNow()),
    );

    _pollTimer = Timer.periodic(_pollInterval, (_) => unawaited(syncNow()));
    unawaited(syncNow());
  }

  Future<void> _reloadSettings() async {
    final db = _db!;
    final url = (await db.getMeta('syncBaseUrl'))?.trim();
    final token = (await db.getMeta('syncToken'))?.trim();

    final changed = url != _url || token != _token;
    _url = url;
    _token = token;

    if (changed) {
      _dirty = true;
      notifyListeners();
    }
  }

  void _onTablesChanged(Set<TableUpdate> updates) {
    final db = _db;
    if (db == null) return;

    // Настройки сервера лежат в sync_meta — перечитываем при их изменении.
    if (updates.any((u) => u.table == db.syncMeta.actualTableName)) {
      unawaited(_reloadSettings());
    }

    if (!isConfigured) return;

    final dataChanged =
        updates.any((u) => db.syncTables.contains(u.table));
    if (!dataChanged) return;

    // Сюда попадает и слияние удалённых данных — будет один холостой push,
    // сервер ответит "без изменений". Это безопасно и гарантирует,
    // что ни одно локальное изменение не потеряется.
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(_pushDebounce, () => unawaited(syncNow()));
  }

  Future<SyncReport?> syncNow() async {
    final db = _db;
    if (db == null || !isConfigured || _syncing) return null;

    _syncing = true;
    try {
      final provider = HttpSyncProvider(_url!, _token!, deviceId: _deviceId);

      var report = const SyncReport(0, 0, 0);
      final revBefore = _lastRemoteRev;
      final remoteRev = await provider.fetchRevision();

      final needPull = remoteRev != revBefore;
      final needPush = _dirty;

      // 1. Тянем данные, только если сервер ушёл вперёд.
      if (needPull) {
        final remote = await provider.pull();
        if (remote != null) {
          report = await db.mergeBundle(remote);
          await SyncLogService.instance
              .logIncoming(report.changes, source: 'Автосинхронизация');

          final rev = (remote['revision'] as num?)?.toInt();
          if (rev != null) {
            _lastRemoteRev = rev;
            await db.setMeta('syncRemoteRev', '$rev');
          }
        } else {
          _lastRemoteRev = 0;
          await db.setMeta('syncRemoteRev', '0');
        }
      }

      // 2. Отправляем локальные изменения.
      if (needPush) {
        final bundle = await db.exportBundle();
        final newRev = await provider.pushBundle(bundle);
        await SyncLogService.instance
            .logOutgoing(bundle, source: 'Автосинхронизация');

        if (newRev != null) {
          _lastRemoteRev = newRev;
          await db.setMeta('syncRemoteRev', '$newRev');
        }
        _dirty = false;
      }

      if (needPull || needPush) {
        lastSyncAt = DateTime.now();
        await db.setMeta('lastSyncAt', lastSyncAt!.toIso8601String());
        UiRefreshSignal.instance.triggerRefresh();
      }

      lastError = null;
      return report;
    } catch (e) {
      lastError = '$e';
      debugPrint('AutoSync error: $e');
      return null;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _tableSub?.cancel();
    _lifecycle?.dispose();
    _pollTimer?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}