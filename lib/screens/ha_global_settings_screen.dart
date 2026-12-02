// lib/screens/ha_global_settings_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/ui_refresh_signal.dart';

class HaGlobalSettingsScreen extends StatefulWidget {
  final AppDatabase db;
  const HaGlobalSettingsScreen({super.key, required this.db});

  @override
  State<HaGlobalSettingsScreen> createState() => _HaGlobalSettingsScreenState();
}

class _HaGlobalSettingsScreenState extends State<HaGlobalSettingsScreen> {
  final TextEditingController _url = TextEditingController();
  final TextEditingController _token = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final url = await widget.db.getMeta('haBaseUrl');
    final token = await widget.db.getMeta('haToken');
    if (!mounted) return;
    _url.text = url ?? '';
    _token.text = token ?? '';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final url = _url.text.trim();
      final token = _token.text.trim();
      await widget.db.setMeta('haBaseUrl', url);
      await widget.db.setMeta('haToken', token);
      UiRefreshSignal.instance.triggerRefresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Сохранено')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки Home Assistant')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewPadding.bottom,
        ),
        children: [
          Text(
            'Общий сервер для всех аквариумов. Отдельный аквариум может '
            'переопределить адрес и токен в своих настройках (например, '
            'если аквариум находится в другом месте).',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text(
            'Настройки хранятся только на этом устройстве и не попадают '
            'в синхронизацию и резервные копии.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'URL сервера',
              hintText: 'http://192.168.1.50:8123',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Access Token',
              hintText: 'eyJhbGciOiJIUzI1NiIs...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }
}