// lib/screens/sync_settings_screen.dart
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../database/app_database.dart';
import '../services/sync_log_service.dart';
import '../services/ui_refresh_signal.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_provider.dart';
import 'sync_log_screen.dart';

class SyncSettingsScreen extends StatefulWidget {
  final AppDatabase db;
  const SyncSettingsScreen({super.key, required this.db});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  String _deviceId = '…';
  String? _lastSync;
  bool _busy = false;

  final TextEditingController _syncUrl = TextEditingController();
  final TextEditingController _syncToken = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _syncUrl.dispose();
    _syncToken.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = await widget.db.deviceId();
    final ls = await widget.db.getMeta('lastSyncAt');
    final url = await widget.db.getMeta('syncBaseUrl');
    final token = await widget.db.getMeta('syncToken');
    if (!mounted) return;
    setState(() {
      _deviceId = id;
      _lastSync = ls;
    });
    _syncUrl.text = url ?? '';
    _syncToken.text = token ?? '';
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _syncNow() async {
    final url = _syncUrl.text.trim();
    final token = _syncToken.text.trim();

    if (url.isEmpty) {
      _toast('Укажите адрес сервера синхронизации');
      return;
    }
    if (token.isEmpty) {
      _toast('Укажите токен сервера');
      return;
    }

    // Настройки сохраняются при синхронизации;
    // автосинхронизация подхватит их сама через sync_meta.
    await widget.db.setMeta('syncBaseUrl', url);
    await widget.db.setMeta('syncToken', token);
    if (!mounted) return;

    setState(() => _busy = true);
    try {
      final sync = SyncEngine(
        widget.db,
        provider: HttpSyncProvider(url, token),
      );
      final r = await sync.syncNow();
      UiRefreshSignal.instance.triggerRefresh();
      _toast('Синхронизация: ${r.summary}');
      await _load();
    } catch (e) {
      _toast('Ошибка синхронизации: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final bundle = await widget.db.exportBundle();
      final bytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(bundle),
      );
      final file = XFile.fromData(
        bytes,
        name:
            'aquarium_backup_${DateTime.now().millisecondsSinceEpoch}.json',
        mimeType: 'application/json',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          text: 'Резервная копия аквариумов',
        ),
      );
    } catch (e) {
      _toast('Ошибка экспорта: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _import() async {
    final picker = FilePickerPlatform.instance;
    final res = await picker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (res.isEmpty) return _toast('Не выбран файл');

    final bytes = await res.single.readAsBytes();
    if (bytes.isEmpty) return _toast('Не удалось прочитать файл');

    setState(() => _busy = true);
    try {
      final bundle =
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final report = await widget.db.mergeBundle(bundle);
      await SyncLogService.instance
          .logIncoming(report.changes, source: 'Импорт JSON');
      UiRefreshSignal.instance.triggerRefresh();
      _toast('Импорт завершён. ${report.summary}');
    } catch (e) {
      _toast('Ошибка импорта: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки синхронизации')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.of(context).viewPadding.bottom,
              ),
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.phone_android, color: cs.primary),
                  title: const Text('ID устройства'),
                  subtitle: Text(_deviceId),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.sync, color: cs.primary),
                  title: const Text('Последняя синхронизация'),
                  subtitle: Text(_lastSync ?? 'никогда'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _syncUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Сервер синхронизации',
                    hintText: 'http://192.168.1.50:8765',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _syncToken,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Токен сервера',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Адрес и токен сохраняются при синхронизации.',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _syncNow,
                  icon: const Icon(Icons.sync),
                  label: const Text('Синхронизировать сейчас'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _export,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Экспорт (JSON)'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _import,
                  icon: const Icon(Icons.download),
                  label: const Text('Импорт / слияние (JSON)'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const SyncLogScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.receipt_long),
                  label: const Text('Журнал синхронизации'),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Импорт не затирает данные — он сливает файлы. Более свежая '
                  'запись (по дате изменения) побеждает.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
    );
  }
}