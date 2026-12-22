// lib/screens/ha_global_settings_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/smart_home_status.dart';
import '../services/ui_refresh_signal.dart';
import 'smart_home_log_screen.dart';

/// Общие настройки умного дома: сервер Home Assistant и SLS-шлюз.
/// Какой бэкенд использует конкретный аквариум — выбирается в его
/// настройках («Умный дом»); здесь только общие адреса и токены.
/// У каждой секции — индикатор связи (зелёный/жёлтый/красный)
/// и кнопка повторной проверки; журнал проверок — в AppBar.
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

  SmartConnectionStatus _haStatus = SmartConnectionStatus.notConfigured;
  SmartConnectionStatus _slsStatus = SmartConnectionStatus.notConfigured;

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
    await _checkBoth();
  }

  Future<void> _checkHa() async {
    setState(() => _haStatus = SmartConnectionStatus.checking);
    final status =
        await SmartHomeStatus.checkHa(_haUrl.text, _haToken.text);
    if (!mounted) return;
    setState(() => _haStatus = status);
  }

  Future<void> _checkSls() async {
    setState(() => _slsStatus = SmartConnectionStatus.checking);
    final status =
        await SmartHomeStatus.checkSls(_slsUrl.text, _slsToken.text);
    if (!mounted) return;
    setState(() => _slsStatus = status);
  }

  Future<void> _checkBoth() async {
    await Future.wait([_checkHa(), _checkSls()]);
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
      await _checkBoth();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  (Color, String) _statusStyle(SmartConnectionStatus status) {
    switch (status) {
      case SmartConnectionStatus.ok:
        return (Colors.green, 'Связь есть');
      case SmartConnectionStatus.authError:
        return (Colors.orange, 'Ошибка авторизации');
      case SmartConnectionStatus.offline:
        return (Colors.red, 'Нет связи');
      case SmartConnectionStatus.checking:
        return (Colors.grey, 'Проверка…');
      case SmartConnectionStatus.notConfigured:
        return (Colors.grey, 'Не настроено');
    }
  }

  Widget _section(
    ColorScheme cs,
    IconData icon,
    String title,
    SmartConnectionStatus status,
    VoidCallback onRecheck,
  ) {
    final (color, label) = _statusStyle(status);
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
        const SizedBox(width: 8),
        Tooltip(
          message: label,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const Spacer(),
        IconButton(
          onPressed: onRecheck,
          tooltip: 'Проверить связь',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.network_check,
            size: 20,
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
      appBar: AppBar(
        title: const Text('Настройки умного дома'),
        actions: [
          IconButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SmartHomeLogScreen(),
              ),
            ),
            tooltip: 'Журнал подключений',
            icon: const Icon(Icons.receipt_long),
          ),
        ],
      ),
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

          _section(cs, Icons.home_work, 'Home Assistant', _haStatus, _checkHa),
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

          _section(cs, Icons.router, 'SLS-шлюз', _slsStatus, _checkSls),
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
