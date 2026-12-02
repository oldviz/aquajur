// lib/services/sync_log_service.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../database/app_database.dart';

class SyncLogEntry {
  final DateTime time;
  final String direction; // in | out
  final String operation; // add | update | delete
  final String table;
  final String summary;
  final String? previous;
  final String source;

  const SyncLogEntry({
    required this.time,
    required this.direction,
    required this.operation,
    required this.table,
    required this.summary,
    required this.source,
    this.previous,
  });

  Map<String, dynamic> toJson() => {
        't': time.millisecondsSinceEpoch,
        'dir': direction,
        'op': operation,
        'table': table,
        'sum': summary,
        'prev': previous,
        'src': source,
      };

  static SyncLogEntry fromJson(Map<String, dynamic> j) => SyncLogEntry(
        time: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        direction: j['dir'] as String,
        operation: j['op'] as String,
        table: j['table'] as String,
        summary: j['sum'] as String,
        previous: j['prev'] as String?,
        source: j['src'] as String? ?? '',
      );
}

/// Локальный журнал синхронизации. Хранится в файле, не в БД,
/// не синхронизируется. Ограничение: 7 дней и максимум 1000 записей.
class SyncLogService extends ChangeNotifier {
  static final SyncLogService instance = SyncLogService._internal();
  factory SyncLogService() => instance;
  SyncLogService._internal();

  static const _retention = Duration(days: 7);
  static const _maxEntries = 1000;
  static const _fileName = 'sync_log.json';

  final List<SyncLogEntry> _entries = [];
  Map<String, Map<String, String>> _sent = {};
  bool _loaded = false;
  Future<void>? _loading;

  List<SyncLogEntry> get entries => List.unmodifiable(_entries.reversed);

  Future<void> init() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  Future<File?> _file() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_fileName');
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    try {
      final f = await _file();
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _entries
          ..clear()
          ..addAll(((j['entries'] as List?) ?? [])
              .map((e) => SyncLogEntry.fromJson(e as Map<String, dynamic>)));
        _sent = ((j['sent'] as Map?) ?? {}).map((k, v) => MapEntry(
              k as String,
              (v as Map).map((a, b) => MapEntry(a as String, b as String)),
            ));
      }
    } catch (_) {
      // повреждённый файл — начинаем с чистого журнала
    }
    _trim();
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final f = await _file();
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode({
        'entries': _entries.map((e) => e.toJson()).toList(),
        'sent': _sent,
      }));
    } catch (_) {}
  }

  void _trim() {
    final cutoff = DateTime.now().subtract(_retention);
    _entries.removeWhere((e) => e.time.isBefore(cutoff));
    if (_entries.length > _maxEntries) {
      _entries.removeRange(0, _entries.length - _maxEntries);
    }
  }

  /// Входящие изменения (из mergeBundle).
  Future<void> logIncoming(List<SyncChange> changes,
      {required String source}) async {
    if (changes.isEmpty) return;
    await init();
    final now = DateTime.now();
    for (final c in changes) {
      _entries.add(SyncLogEntry(
        time: now,
        direction: 'in',
        operation: c.operation,
        table: c.table,
        summary: c.summary,
        previous: c.previous,
        source: source,
      ));
    }
    _trim();
    notifyListeners();
    await _save();
  }

  /// Исходящие: сравниваем bundle с последним отправленным снимком,
  /// чтобы в лог попали только реальные изменения.
  Future<void> logOutgoing(Map<String, dynamic> bundle,
      {required String source}) async {
    await init();

    final testNames = _namesFrom(bundle, 'test_types');
    final fertNames = _namesFrom(bundle, 'fertilizer_types');
    final aqNames = _namesFrom(bundle, 'aquariums');

    final current = <String, Map<String, String>>{};
    final changed = <SyncLogEntry>[];
    final now = DateTime.now();
    final firstSnapshot = _sent.isEmpty;

    for (final table in bundle.keys) {
      final rows = bundle[table];
      if (rows is! List) continue;
      final map = <String, String>{};
      for (final raw in rows) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final id = row['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final ts = _ts(row['updated_at']);
        map[id] = ts;

        if (firstSnapshot) continue;
        final old = _sent[table]?[id];
        if (old == ts) continue;

        final deleted = row['deleted'] == true ||
            row['deleted'] == 1 ||
            row['deleted'] == '1';
        changed.add(SyncLogEntry(
          time: now,
          direction: 'out',
          operation: deleted ? 'delete' : (old == null ? 'add' : 'update'),
          table: table,
          summary: describeSyncRow(
            table,
            row,
            testTypeNames: testNames,
            fertTypeNames: fertNames,
            aquariumNames: aqNames,
          ),
          source: source,
        ));
      }
      current[table] = map;
    }

    _sent = current;
    if (changed.isNotEmpty) {
      _entries.addAll(changed);
      _trim();
      notifyListeners();
    }
    await _save();
  }

  Map<String, String> _namesFrom(Map<String, dynamic> bundle, String table) {
    final rows = bundle[table];
    if (rows is! List) return {};
    return {
      for (final r in rows)
        if (r is Map && r['id'] != null)
          r['id'].toString(): (r['name']?.toString() ?? ''),
    };
  }

  String _ts(dynamic v) {
    if (v == null) return '0';
    if (v is int) return v.toString();
    if (v is String) {
      final d = DateTime.tryParse(v);
      if (d != null) return (d.millisecondsSinceEpoch ~/ 1000).toString();
      return v;
    }
    return v.toString();
  }

  Future<void> clear() async {
    await init();
    _entries.clear();
    notifyListeners();
    await _save();
  }
}