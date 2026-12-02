// lib/database/db_models.dart
part of 'app_database.dart';

class AquariumTileData {
  final Aquarium aquarium;
  final DateTime? lastActivity;
  const AquariumTileData(this.aquarium, this.lastActivity);
}

class WaterTestWithTypeName {
  final WaterTest test;
  final String typeName;
  const WaterTestWithTypeName(this.test, this.typeName);
}

class FertilizerApplicationWithTypeName {
  final FertilizerApplication application;
  final String typeName;
  const FertilizerApplicationWithTypeName(this.application, this.typeName);
}

/// Одно конкретное изменение записи (для журнала синхронизации).
class SyncChange {
  final String table;
  final String recordId;
  final String operation; // add | update | delete
  final String summary;
  final String? previous;

  const SyncChange({
    required this.table,
    required this.recordId,
    required this.operation,
    required this.summary,
    this.previous,
  });
}

class TableSyncStats {
  final int inserted;
  final int updated;
  final int skipped;

  const TableSyncStats({
    this.inserted = 0,
    this.updated = 0,
    this.skipped = 0,
  });

  bool get hasChanges => inserted > 0 || updated > 0;
}

class SyncReport {
  final int inserted;
  final int updated;
  final int skipped;
  final int skippedNewerLocal;
  final int skippedInvalid;
  final Map<String, TableSyncStats> byTable;
  final List<SyncChange> changes;

  const SyncReport(
    this.inserted,
    this.updated,
    this.skipped, {
    this.skippedNewerLocal = 0,
    this.skippedInvalid = 0,
    this.byTable = const {},
    this.changes = const [],
  });

  String get summary {
    if (byTable.isEmpty) {
      final base =
          'добавлено: $inserted, обновлено: $updated, пропущено: $skipped';
      final details = <String>[];
      if (skippedNewerLocal > 0) {
        details.add('локальная версия новее: $skippedNewerLocal');
      }
      if (skippedInvalid > 0) {
        details.add('некорректных: $skippedInvalid');
      }
      if (details.isEmpty) return base;
      return '$base (${details.join(', ')})';
    }

    final lines = <String>[];
    byTable.forEach((table, stats) {
      if (!stats.hasChanges) return;
      final parts = <String>[];
      if (stats.inserted > 0) parts.add('+${stats.inserted}');
      if (stats.updated > 0) parts.add('~${stats.updated}');
      lines.add('${_syncTableTitle(table)}: ${parts.join(', ')}');
    });

    if (lines.isEmpty) lines.add('Изменений нет');

    final unchanged = skipped - skippedInvalid;
    if (unchanged > 0) lines.add('Без изменений: $unchanged');
    if (skippedInvalid > 0) {
      lines.add('Некорректных записей: $skippedInvalid');
    }
    return lines.join('\n');
  }
}

String _syncTableTitle(String table) {
  switch (table) {
    case 'aquariums':
      return 'Аквариумы';
    case 'aquarium_lights':
      return 'Освещение';
    case 'test_types':
      return 'Типы тестов';
    case 'water_tests':
      return 'Тесты воды';
    case 'fertilizer_types':
      return 'Типы удобрений';
    case 'fertilizer_applications':
      return 'Внесения удобрений';
    case 'maintenance_records':
      return 'Обслуживание';
    case 'hydrobionts':
      return 'Обитатели';
    case 'notes':
      return 'Заметки';
    default:
      return table;
  }
}

/// Человекочитаемое описание строки любой синхронизируемой таблицы.
/// Используется и для входящих (mergeBundle), и для исходящих (журнал).
String describeSyncRow(
  String table,
  Map<String, dynamic> row, {
  Map<String, String> testTypeNames = const {},
  Map<String, String> fertTypeNames = const {},
  Map<String, String> aquariumNames = const {},
}) {
  String date(dynamic v) {
    if (v == null) return 'без даты';
    final d = _asDate(v);
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd.$mm.${d.year}';
  }

  String num(dynamic v) {
    final x = _asDouble(v);
    return x == x.roundToDouble()
        ? x.toStringAsFixed(0)
        : x.toStringAsFixed(2);
  }

  String prefix() {
    final aid = _asString(row['aquarium_id']);
    final name = aquariumNames[aid];
    return (name == null || name.isEmpty) ? '' : '$name • ';
  }

  switch (table) {
    case 'water_tests':
      final typeName =
          testTypeNames[_asString(row['test_type_id'])] ?? 'Тест';
      return '${prefix()}$typeName: ${_asString(row['value'])} '
          '(${date(row['test_date'])})';

    case 'fertilizer_applications':
      final typeName =
          fertTypeNames[_asString(row['fertilizer_type_id'])] ?? 'Удобрение';
      return '${prefix()}$typeName: ${num(row['dosage'])} мг/л, '
          'всего ${num(row['total_amount'])} (${date(row['action_date'])})';

    case 'maintenance_records':
      final type = _asString(row['maintenance_type']);
      final amount = _asDouble(row['volume_or_amount']);
      final vol = amount > 0 ? ', ${num(amount)} л' : '';
      return '${prefix()}$type$vol (${date(row['action_date'])})';

    case 'hydrobionts':
      final action =
          _asString(row['action']) == 'removed' ? 'убрано' : 'посажено';
      return '${prefix()}${_asString(row['species'])} '
          '×${_asInt(row['quantity'])}, $action (${date(row['action_date'])})';

    case 'notes':
      var text = _asString(row['content']);
      if (text.length > 60) text = '${text.substring(0, 60)}…';
      return '${prefix()}Заметка: $text (${date(row['note_date'])})';

    case 'aquariums':
      final launch = row['launch_date'];
      final l = launch == null ? '' : ', запуск ${date(launch)}';
      return '${_asString(row['name'])}: ${_asInt(row['volume'])} л, '
          '${num(row['length_cm'])}×${num(row['width_cm'])}×'
          '${num(row['height_cm'])} см$l';

    case 'aquarium_lights':
      return '${prefix()}${_asString(row['light_type'])}: '
          '${num(row['power_w'])} Вт, '
          '${_asString(row['start_time'])}–${_asString(row['end_time'])}';

    case 'test_types':
    case 'fertilizer_types':
      return _asString(row['name']);

    default:
      return _asString(row['id']);
  }
}