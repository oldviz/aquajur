// lib/screens/ha_global_settings_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/ui_refresh_signal.dart';

/// Общие настройки умного дома: сервер Home Assistant и SLS-шлюз.
/// Какой бэкенд использует конкретный аквариум — выбирается в его
/// настройках («Умный дом»); здесь только общие адреса и токены.
class HaGlobalSettingsScreen extends StatefulWidget {
  final AppDatabase db;
  const HaGlobalSettingsScreen({super.key, required this.db});

  @override
  State<HaGlobalSettingsScreen> createState() => _HaGlobalSettingsScreenState();
}

class _HaGlobalSettingsScreenState extends State<HaGlobalSettingsScreen> {
  final TextEditingController _haUrl = TextEditingController();
  final TextEditingController _haToken = TextEditingController();
  final TextEditingController _slsUrl = TextEditingController();
  final TextEditingController _slsToken = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _haUrl.dispose();
    _haToken.dispose();
    _slsUrl.dispose();
    _slsToken.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final haUrl = await widget.db.getMeta('haBaseUrl');
    final haToken = await widget.db.getMeta('haToken');
    final slsUrl = await widget.db.getMeta('slsBaseUrl');
    final slsToken = await widget.db.getMeta('slsToken');
    if (!mounted) return;
    _haUrl.text = haUrl ?? '';
    _haToken.text = haToken ?? '';
    _slsUrl.text = slsUrl ?? '';
    _slsToken.text = slsToken ?? '';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.db.setMeta('haBaseUrl', _haUrl.text.trim());
      await widget.db.setMeta('haToken', _haToken.text.trim());
      await widget.db.setMeta('slsBaseUrl', _slsUrl.text.trim());
      await widget.db.setMeta('slsToken', _slsToken.text.trim());
      UiRefreshSignal.instance.triggerRefresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Сохранено')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _section(ColorScheme cs, IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 20, color: cs.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: cs.primary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки умного дома')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewPadding.bottom,
        ),
        children: [
          Text(
            'Общие серверы для всех аквариумов. Отдельный аквариум может '
            'переопределить адрес и токен в своих настройках и выбрать '
            'бэкенд (Home Assistant или SLS-шлюз).',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text(
            'Настройки хранятся только на этом устройстве и не попадают '
            'в синхронизацию и резервные копии.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),

          _section(cs, Icons.home_work, 'Home Assistant'),
          const SizedBox(height: 12),
          TextField(
            controller: _haUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'URL сервера',
              hintText: 'http://192.168.1.50:8123',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _haToken,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Access Token',
              hintText: 'eyJhbGciOiJIUzI1NiIs...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),

          _section(cs, Icons.router, 'SLS-шлюз'),
          const SizedBox(height: 12),
          TextField(
            controller: _slsUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Адрес шлюза',
              hintText: 'http://192.168.1.60',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _slsToken,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Токен (Settings → Users на шлюзе)',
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
