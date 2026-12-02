// lib/screens/aquarium_ha_settings_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';

/// Экран настроек Home Assistant для конкретного аквариума:
/// переопределение сервера/токена и датчик температуры.
///
/// Привязки выключателей света здесь НЕ живут — они настраиваются
/// в карточке каждого светильника на экране «Настройки света».
class AquariumHaSettingsScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;

  const AquariumHaSettingsScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<AquariumHaSettingsScreen> createState() =>
      _AquariumHaSettingsScreenState();
}

class _AquariumHaSettingsScreenState extends State<AquariumHaSettingsScreen> {
  late final TextEditingController _haBaseUrl =
      TextEditingController(text: widget.aquarium.haBaseUrl ?? '');
  late final TextEditingController _haAccessToken =
      TextEditingController(text: widget.aquarium.haAccessToken ?? '');
  late final TextEditingController _haTempEntityId =
      TextEditingController(text: widget.aquarium.haTempEntityId ?? '');

  bool _isSaving = false;

  @override
  void dispose() {
    _haBaseUrl.dispose();
    _haAccessToken.dispose();
    _haTempEntityId.dispose();
    super.dispose();
  }

  String? _emptyToNull(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      // Пишем только HA-поля. Остальные данные аквариума не трогаем.
      await widget.db.updateAquariumHa(
        widget.aquarium.id,
        haBaseUrl: _emptyToNull(_haBaseUrl),
        haAccessToken: _emptyToNull(_haAccessToken),
        haTempEntityId: _emptyToNull(_haTempEntityId),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Настройки сохранены')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка сохранения: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      } else {
        _isSaving = false;
      }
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
    final mq = MediaQuery.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('HA: ${widget.aquarium.name}'),
        actions: [
          if (_isSaving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              onPressed: _save,
              tooltip: 'Сохранить',
              icon: const Icon(Icons.save),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, mq.viewInsets.bottom + 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Пустые поля подключения = общий сервер из настроек приложения. '
              'Заполняйте, только если этот аквариум на другом сервере.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),

            _section(cs, Icons.home_work, 'Подключение'),
            const SizedBox(height: 12),
            TextField(
              controller: _haBaseUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL сервера (переопределение)',
                hintText: 'http://192.168.1.50:8123',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _haAccessToken,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Access Token (переопределение)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 24),

            _section(cs, Icons.thermostat, 'Датчики'),
            const SizedBox(height: 12),
            TextField(
              controller: _haTempEntityId,
              decoration: const InputDecoration(
                labelText: 'Entity ID датчика температуры',
                hintText: 'sensor.aquarium_temperature',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}