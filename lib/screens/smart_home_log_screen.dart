// lib/screens/smart_home_log_screen.dart
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../services/smart_home_log.dart';

/// Журнал проверок связи и авторизации умного дома (локальный).
class SmartHomeLogScreen extends StatefulWidget {
  const SmartHomeLogScreen({super.key});

  @override
  State<SmartHomeLogScreen> createState() => _SmartHomeLogScreenState();
}

class _SmartHomeLogScreenState extends State<SmartHomeLogScreen> {
  List<SmartHomeLogEntry> _entries = const [];
  bool _loading = true;

  static final _fmt = DateFormat('dd.MM.yyyy HH:mm:ss');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await SmartHomeLog.entries();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить журнал?'),
        content: const Text('Все записи проверок будут удалены.'),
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
    if (confirmed != true) return;
    await SmartHomeLog.clear();
    await _load();
  }

  (Color, String) _statusStyle(String status) {
    switch (status) {
      case 'ok':
        return (Colors.green, 'Успешно');
      case 'authError':
        return (Colors.orange, 'Ошибка авторизации');
      case 'offline':
        return (Colors.red, 'Нет связи');
      default:
        return (Colors.grey, 'Ошибка');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Журнал подключений'),
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: _entries.isEmpty ? null : _clear,
            tooltip: 'Очистить журнал',
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? Center(
                  child: Text(
                    'Журнал пуст. Проверки выполняются при открытии '
                    'и сохранении настроек умного дома.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    16 + MediaQuery.of(context).viewPadding.bottom,
                  ),
                  itemCount: _entries.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final e = _entries[i];
                    final (color, label) = _statusStyle(e.status);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${e.backend} · $label',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  e.message,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _fmt.format(e.time),
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
