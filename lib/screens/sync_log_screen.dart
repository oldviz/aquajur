// lib/screens/sync_log_screen.dart
import 'package:material_ui/material_ui.dart';
import '../services/sync_log_service.dart';

class SyncLogScreen extends StatefulWidget {
  const SyncLogScreen({super.key});

  @override
  State<SyncLogScreen> createState() => _SyncLogScreenState();
}

class _SyncLogScreenState extends State<SyncLogScreen> {
  final _log = SyncLogService.instance;
  String _filter = 'all'; // all | in | out

  @override
  void initState() {
    super.initState();
    _log.init();
  }

  String _opLabel(String op) {
    switch (op) {
      case 'add':
        return 'добавлено';
      case 'update':
        return 'изменено';
      case 'delete':
        return 'удалено';
      default:
        return op;
    }
  }

  Color _opColor(String op, ColorScheme cs) {
    switch (op) {
      case 'add':
        return Colors.green;
      case 'delete':
        return Colors.redAccent;
      default:
        return cs.primary;
    }
  }

  String _fmt(DateTime d) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}.${d.year} ${p(d.hour)}:${p(d.minute)}:${p(d.second)}';
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить журнал?'),
        content: const Text(
          'Все записи журнала будут удалены на этом устройстве.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _log.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Журнал синхронизации'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Очистить',
            onPressed: _confirmClear,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _log,
        builder: (_, __) {
          final all = _log.entries;
          final items = _filter == 'all'
              ? all
              : all.where((e) => e.direction == _filter).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SegmentedButton<String>(
                  // Убран значок-галочка у выбранного пункта, чтобы
                  // подписи не переносились. Выбор подсвечивается цветом.
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('Все')),
                    ButtonSegment(value: 'in', label: Text('Получено')),
                    ButtonSegment(value: 'out', label: Text('Отправлено')),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (s) =>
                      setState(() => _filter = s.first),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          'Журнал пуст',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final e = items[i];
                          final isIn = e.direction == 'in';
                          return ExpansionTile(
                            leading: Icon(
                              isIn ? Icons.download : Icons.upload,
                              color: _opColor(e.operation, cs),
                            ),
                            title: Text(
                              e.summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14),
                            ),
                            subtitle: Text(
                              '${isIn ? 'получено' : 'отправлено'} • '
                              '${_opLabel(e.operation)} • ${_fmt(e.time)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            childrenPadding:
                                const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            expandedCrossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              if (e.previous != null)
                                Text(
                                  'Было: ${e.previous}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              if (e.previous != null)
                                const SizedBox(height: 4),
                              Text(
                                'Стало: ${e.summary}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Источник: ${e.source}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              Padding(
                // Дополнительный отступ снизу, чтобы строку не закрывала
                // системная панель навигации.
                padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomInset),
                child: Text(
                  'Хранится 7 дней, не более 1000 записей. '
                  'Журнал локальный и не синхронизируется.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}