// lib/screens/aquarium_ha_settings_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/sls_service.dart';
import '../widgets/sls_device_picker.dart';

/// Экран настроек умного дома для конкретного аквариума:
/// выбор бэкенда (Home Assistant / SLS-шлюз / выключено),
/// переопределение сервера/токена и датчик температуры.
///
/// Поля неактивного бэкенда СКРЫТЫ, но их данные сохраняются —
/// переключение туда-обратно ничего не теряет.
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
  late String _backend = widget.aquarium.smartBackend;

  late final TextEditingController _haBaseUrl =
      TextEditingController(text: widget.aquarium.haBaseUrl ?? '');
  late final TextEditingController _haAccessToken =
      TextEditingController(text: widget.aquarium.haAccessToken ?? '');
  late final TextEditingController _haTempEntityId =
      TextEditingController(text: widget.aquarium.haTempEntityId ?? '');

  late final TextEditingController _slsBaseUrl =
      TextEditingController(text: widget.aquarium.slsBaseUrl ?? '');
  late final TextEditingController _slsToken =
      TextEditingController(text: widget.aquarium.slsToken ?? '');
  late final TextEditingController _slsTempDev =
      TextEditingController(text: widget.aquarium.slsTempDev ?? '');

  String? _globalSlsUrl;
  String? _globalSlsToken;

  Map<String, dynamic>? _sensorInfo;
  bool _sensorLoading = false;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadGlobals();
  }

  Future<void> _loadGlobals() async {
    final url = await widget.db.getMeta('slsBaseUrl');
    final token = await widget.db.getMeta('slsToken');
    if (!mounted) return;
    setState(() {
      _globalSlsUrl = url;
      _globalSlsToken = token;
    });
    if (_slsTempDev.text.trim().isNotEmpty) {
      _refreshSensorInfo();
    }
  }

  /// Текущие показатели датчика: температура, батарея, сигнал.
  Future<void> _refreshSensorInfo() async {
    final url = SlsService.effective(_slsBaseUrl.text, _globalSlsUrl);
    final token = SlsService.effective(_slsToken.text, _globalSlsToken);
    final dev = _slsTempDev.text.trim();
    if (url == null || token == null || dev.isEmpty) return;
    setState(() => _sensorLoading = true);
    final info = await SlsService.fetchSensorInfo(url, token, dev);
    if (!mounted) return;
    setState(() {
      _sensorInfo = info;
      _sensorLoading = false;
    });
  }

  String _sensorInfoText() {
    if (_sensorLoading) return 'Чтение датчика…';
    final info = _sensorInfo;
    if (info == null) return 'Показатели датчика — кнопка обновления справа';
    final parts = [
      if (info['temperature'] != null) '${info['temperature']} °C',
      if (info['battery'] != null) 'батарея ${info['battery']}%',
      if (info['linkquality'] != null) 'сигнал ${info['linkquality']}',
    ];
    return parts.isEmpty ? 'Датчик не отдал показаний' : parts.join(' · ');
  }

  @override
  void dispose() {
    _haBaseUrl.dispose();
    _haAccessToken.dispose();
    _haTempEntityId.dispose();
    _slsBaseUrl.dispose();
    _slsToken.dispose();
    _slsTempDev.dispose();
    super.dispose();
  }

  String? _emptyToNull(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _pickTempDevice() async {
    final url = SlsService.effective(_slsBaseUrl.text, _globalSlsUrl);
    final token = SlsService.effective(_slsToken.text, _globalSlsToken);
    if (url == null || token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала укажите адрес шлюза и токен '
              '(здесь или в общих настройках умного дома)'),
        ),
      );
      return;
    }
    final picked = await pickSlsDevice(context, baseUrl: url, token: token);
    if (picked != null && mounted) {
      setState(() => _slsTempDev.text = picked);
    }
  }

  Future<void> _deployLogger() async {
    final url = SlsService.effective(_slsBaseUrl.text, _globalSlsUrl);
    final token = SlsService.effective(_slsToken.text, _globalSlsToken);
    final dev = _slsTempDev.text.trim();
    if (url == null || token == null || dev.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Укажите адрес шлюза, токен и датчик температуры'),
        ),
      );
      return;
    }
    final ok =
        await SlsService.deployLogger(url, token, widget.aquarium.id, dev);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Логгер развёрнут: запись каждые 30 минут'
            : 'Не удалось развернуть логгер — проверьте подключение'),
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      // Пишем настройки обоих бэкендов: скрытые поля не теряются.
      await widget.db.updateAquariumSmart(
        widget.aquarium.id,
        smartBackend: _backend,
        haBaseUrl: _emptyToNull(_haBaseUrl),
        haAccessToken: _emptyToNull(_haAccessToken),
        haTempEntityId: _emptyToNull(_haTempEntityId),
        slsBaseUrl: _emptyToNull(_slsBaseUrl),
        slsToken: _emptyToNull(_slsToken),
        slsTempDev: _emptyToNull(_slsTempDev),
      );

      // При уходе с SLS снимаем расписания света на шлюзе,
      // иначе cron продолжит щёлкать светом без приложения.
      if (widget.aquarium.smartBackend == 'sls' && _backend != 'sls') {
        try {
          final url =
              SlsService.effective(_emptyToNull(_slsBaseUrl), _globalSlsUrl);
          final token =
              SlsService.effective(_emptyToNull(_slsToken), _globalSlsToken);
          if (url != null && token != null) {
            final lights = await widget.db.lightsOf(widget.aquarium.id);
            for (final l in lights) {
              if ((l.slsDev ?? '').trim().isEmpty) continue;
              await SlsService.applyLightSchedule(url, token, l.id,
                  dev: '', startTime: '', endTime: '');
            }
          }
        } catch (e) {
          debugPrint('SLS: не удалось снять расписания: $e');
        }
      }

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
        title: Text('Умный дом: ${widget.aquarium.name}'),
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
            // Выбор бэкенда: поля неактивного скрываются.
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'ha', label: Text('Home Assistant')),
                ButtonSegment(value: 'sls', label: Text('SLS')),
                ButtonSegment(value: 'off', label: Text('Выкл')),
              ],
              selected: {_backend},
              onSelectionChanged: (s) => setState(() => _backend = s.first),
            ),
            const SizedBox(height: 16),

            if (_backend == 'off')
              Text(
                'Умный дом для этого аквариума выключен: температура '
                'и свет с плиток не опрашиваются. Настройки обоих '
                'бэкендов сохранены и вернутся при переключении.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),

            if (_backend == 'ha') ...[
              Text(
                'Пустые поля подключения = общий сервер из настроек '
                'приложения. Заполняйте, только если этот аквариум '
                'на другом сервере.',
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

            if (_backend == 'sls') ...[
              Text(
                'Пустые поля подключения = общий шлюз из настроек '
                'приложения. Токен создаётся на шлюзе в Settings → Users.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              _section(cs, Icons.router, 'Подключение к шлюзу'),
              const SizedBox(height: 12),
              TextField(
                controller: _slsBaseUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Адрес шлюза (переопределение)',
                  hintText: 'http://192.168.1.60',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _slsToken,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Токен (переопределение)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 24),
              _section(cs, Icons.thermostat, 'Датчики'),
              const SizedBox(height: 12),
              TextField(
                controller: _slsTempDev,
                decoration: InputDecoration(
                  labelText: 'Адрес датчика температуры',
                  hintText: '0x00124b00...',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    onPressed: _pickTempDevice,
                    tooltip: 'Выбрать из списка устройств',
                    icon: Icon(Icons.list, color: cs.primary),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Живые показатели датчика: температура, батарея, сигнал.
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _sensorInfoText(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sensorLoading ? null : _refreshSensorInfo,
                    tooltip: 'Прочитать датчик',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.refresh, size: 18, color: cs.primary),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _deployLogger,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Развернуть логгер температуры на шлюзе'),
              ),
              const SizedBox(height: 4),
              Text(
                'Логгер пишет показания каждые 30 минут в файл шлюза; '
                'приложение забирает их в свой архив при обновлении — '
                'история копится даже при выключенном телефоне.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
