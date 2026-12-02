// sync_engine.dart
import '../database/app_database.dart';
import '../services/sync_log_service.dart';
import 'sync_provider.dart';

class SyncEngine {
  final AppDatabase db;
  SyncProvider provider;

  SyncEngine(this.db, {SyncProvider? provider})
      : provider = provider ?? DisabledSyncProvider();

  Future<SyncReport> syncNow() async {
    if (!provider.isConfigured) {
      throw StateError('Синхронизация не настроена. Используйте экспорт/импорт.');
    }

    var report = const SyncReport(0, 0, 0);

    final remote = await provider.pull();
    if (remote != null) {
      report = await db.mergeBundle(remote);
      await SyncLogService.instance
          .logIncoming(report.changes, source: 'Синхронизация');
    }

    final bundle = await db.exportBundle();
    await provider.push(bundle);
    await SyncLogService.instance
        .logOutgoing(bundle, source: 'Синхронизация');

    await db.setMeta('lastSyncAt', DateTime.now().toIso8601String());
    return report;
  }
}