// lib/screens/aquarium_lights_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../database/app_database.dart';
import '../services/sls_service.dart';
import '../widgets/form_helpers.dart';
import '../widgets/sls_device_picker.dart';

/// Экран настроек освещения аквариума: тип светильника, мощность,
/// время включения/выключения и привязка выключателя умного дома
/// (Home Assistant entity или адрес устройства SLS-шлюза — по бэкенду
/// аквариума). Интервалы работы при SLS-бэкенде станут расписанием
/// на шлюзе (следующий этап).
///
/// Этот экран — единственный владелец данных светильников.
class AquariumLightsScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;

  const AquariumLightsScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<AquariumLightsScreen> createState() => _AquariumLightsScreenState();
}

class _AquariumLightsScreenState extends State<AquariumLightsScreen> {
  List<_LightEntry> _lights = [];
  bool _isLoading = true;
  bool _isSaving = false;
  String? _globalSlsUrl;
  String? _globalSlsToken;
  final Map<_LightEntry, String> _signal = {};

  bool get _isSls => widget.aquarium.smartBackend == 'sls';

  @override
  void initState() {
    super.initState();
    _loadLights();
    _loadSlsGlobals();
  }

  Future<void> _loadSlsGlobals() async {
    final url = await widget.db.getMeta('slsBaseUrl');
    final token = await widget.db.getMeta('slsToken');
    if (!mounted) return;
    setState(() {
      _globalSlsUrl = url;
      _globalSlsToken = token;
    });
  }

  Future<void> _pickLightDevice(_LightEntry entry) async {
    final url = SlsService.effective(widget.aquarium.slsBaseUrl, _globalSlsUrl);
    final token = SlsService.effective(widget.aquarium.slsToken, _globalSlsToken);
    if (url == null || token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала настройте SLS-шлюз '
              '(«Умный дом» в настройках аквариума)'),
        ),
      );
      return;
    }
    final picked = await pickSlsDevice(context, baseUrl: url, token: token);
    if (picked != null && mounted) {
      setState(() => entry.slsDev.text = picked);
      _refreshSignal(entry);
    }
  }

  /// Выбор канала многоканального реле: имена состояний берём
  /// из списка устройств шлюза (state, state_l1…).
  Future<void> _pickChannel(_LightEntry entry) async {
    final url = SlsService.effective(widget.aquarium.slsBaseUrl, _globalSlsUrl);
    final token = SlsService.effective(widget.aquarium.slsToken, _globalSlsToken);
    final dev = entry.slsDev.text.trim();
    if (url == null || token == null || dev.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала выберите устройство SLS')),
      );
      return;
    }
    try {
      // Каналы обнаруживаем опросом кэша шлюза (state, state_l1…):
      // список устройств прошивки может не содержать состояний.
      var channels = await SlsService.fetchDeviceChannels(url, token, dev);
      if (channels.isEmpty) {
        final devices = await SlsService.fetchDevices(url, token);
        for (final d in devices) {
          if (d.address == dev) {
            channels = d.channels;
            break;
          }
        }
      }
      if (!mounted) return;
      if (channels.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Каналы не обнаружены. Введите имя состояния '
                'вручную, например state_l1.'),
          ),
        );
        return;
      }
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Канал реле',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(ctx).colorScheme.onSurface,
                  ),
                ),
              ),
              for (final c in channels)
                ListTile(
                  dense: true,
                  title: Text(c),
                  onTap: () => Navigator.pop(ctx, c),
                ),
            ],
          ),
        ),
      );
      if (picked != null && mounted) {
        setState(() => entry.slsChannel.text = picked);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось получить каналы: $e')),
      );
    }
  }

  /// Уровень сигнала устройства (linkquality).
  Future<void> _refreshSignal(_LightEntry entry) async {
    final url = SlsService.effective(widget.aquarium.slsBaseUrl, _globalSlsUrl);
    final token = SlsService.effective(widget.aquarium.slsToken, _globalSlsToken);
    final dev = entry.slsDev.text.trim();
    if (url == null || token == null || dev.isEmpty) return;
    final values =
        await SlsService.fetchDeviceValues(url, token, dev, ['linkquality']);
    if (!mounted) return;
    setState(() {
      _signal[entry] = values['linkquality']?.toString() ?? '—';
    });
  }

  @override
  void dispose() {
    for (final entry in _lights) {
      entry.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLights() async {
    final lights = await widget.db.lightsOf(widget.aquarium.id);
    if (!mounted) return;

    for (final entry in _lights) {
      entry.dispose();
    }

    final entries = lights
        .map(
          (light) => _LightEntry(
            id: light.id,
            typeText: light.lightType,
            powerText: _formatOptionalNumber(light.powerW),
            startTime: light.startTime,
            endTime: light.endTime,
            switchEntityText: light.haSwitchEntityId ?? '',
            slsDevText: light.slsDev ?? '',
            slsChannelText: light.slsChannel,
            origStartTime: light.startTime,
            origEndTime: light.endTime,
            origSlsDev: light.slsDev ?? '',
            origSlsChannel: light.slsChannel,
          ),
        )
        .toList();

    setState(() {
      _lights = entries;
      _isLoading = false;
    });

    // Уровень сигнала для привязанных SLS-устройств.
    if (_isSls) {
      for (final entry in entries) {
        if (entry.slsDev.text.trim().isNotEmpty) {
          _refreshSignal(entry);
        }
      }
    }
  }

  void _addLight() {
    setState(() {
      _lights.add(_LightEntry(isNew: true));
    });
  }

  void _removeLight(int index) {
    if (index < 0 || index >= _lights.length) return;

    final entry = _lights[index];

    setState(() {
      _lights.removeAt(index);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      entry.dispose();
    });
  }

  double? _parseNumber(String? value) {
    final normalized = (value ?? '').trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  String _capitalizeFirst(String value) {
    final match = RegExp(r'\S').firstMatch(value);
    if (match == null) return value;

    final index = match.start;
    final char = value[index];
    final upper = char.toUpperCase();
    if (char == upper) return value;

    return value.replaceRange(index, index + 1, upper);
  }

  String? _emptyToNull(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _pickTime({
    required bool isStart,
    required int index,
  }) async {
    if (index < 0 || index >= _lights.length) return;

    final entry = _lights[index];
    final currentValue = isStart ? entry.startTime : entry.endTime;
    final initialTime = _parseTime(currentValue) ?? TimeOfDay.now();

    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );

    if (picked == null || !mounted) return;

    setState(() {
      if (isStart) {
        entry.startTime = _formatTime(picked);
      } else {
        entry.endTime = _formatTime(picked);
      }
    });
  }

  TimeOfDay? _parseTime(String value) {
    final parts = value.split(':');
    if (parts.length < 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;

    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatTime(TimeOfDay value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final keptLightIds = <String>{};

      for (final entry in _lights) {
        final type = _capitalizeFirst(entry.type.text.trim());
        if (type.isEmpty) continue;

        final power = _parseNumber(entry.power.text) ?? 0;

        // upsertLight без параметра привязки: текущая привязка
        // выключателя при этом не затирается.
        final savedId = await widget.db.upsertLight(
          widget.aquarium.id,
          entry.id,
          type,
          power,
          entry.startTime,
          entry.endTime,
        );
        entry.id = savedId;

        // Явно записываем привязки выключателей обоих бэкендов.
        // Пустое поле = привязка снята (запишется null).
        await widget.db.updateLightSwitch(
          savedId,
          _emptyToNull(entry.switchEntity),
        );
        await widget.db.updateLightSlsBinding(
          savedId,
          _emptyToNull(entry.slsDev),
          entry.slsChannel.text,
        );

        keptLightIds.add(savedId);
      }

      final oldLights = await widget.db.lightsOf(widget.aquarium.id);
      for (final light in oldLights) {
        if (!keptLightIds.contains(light.id)) {
          await widget.db.removeLight(light.id);
        }
      }

      // SLS: интервалы работы становятся расписанием на шлюзе (cron).
      if (_isSls) {
        final url =
            SlsService.effective(widget.aquarium.slsBaseUrl, _globalSlsUrl);
        final token =
            SlsService.effective(widget.aquarium.slsToken, _globalSlsToken);
        if (url != null && token != null) {
          var failed = 0;
          for (final entry in _lights) {
            final id = entry.id;
            if (id == null) continue;
            // Не трогаем cron на шлюзе, если расписание не менялось:
            // пользователь мог просто зайти посмотреть и сохранить.
            final dev = _emptyToNull(entry.slsDev) ?? '';
            final channel = entry.slsChannel.text.trim().isEmpty
                ? 'state'
                : entry.slsChannel.text.trim();
            final changed = entry.isNew ||
                entry.startTime != entry.origStartTime ||
                entry.endTime != entry.origEndTime ||
                dev != entry.origSlsDev.trim() ||
                channel != entry.origSlsChannel.trim();
            if (!changed) continue;
            final ok = await SlsService.applyLightSchedule(
              url,
              token,
              id,
              dev: dev,
              startTime: entry.startTime,
              endTime: entry.endTime,
              stateName: channel,
            );
            if (!ok) failed++;
          }
          // Удалённые светильники — снимаем их расписания.
          for (final light in oldLights) {
            if (!keptLightIds.contains(light.id) &&
                (light.slsDev ?? '').trim().isNotEmpty) {
              await SlsService.applyLightSchedule(
                url,
                token,
                light.id,
                dev: '',
                startTime: '',
                endTime: '',
              );
            }
          }
          if (failed > 0 && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Не удалось применить расписания: $failed шт. '
                  'Проверьте подключение к шлюзу.',
                ),
              ),
            );
          }
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Освещение сохранено')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка сохранения: $e'),
            backgroundColor: Colors.redAccent,
          ),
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

  Widget _timeField({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(value),
            Icon(
              Icons.access_time,
              size: 18,
              color: colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('Освещение: ${widget.aquarium.name}'),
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
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                mq.viewInsets.bottom + 24,
              ),
              children: [
                Text(
                  _isSls
                      ? 'Адрес устройства нужен для управления светом через '
                          'SLS-шлюз (лампочка на плитке аквариума). '
                          'Интервалы включения/выключения применяются '
                          'на шлюзе как расписание (cron) при сохранении: '
                          'в Actions → Files появится скрипт aq_light_…. '
                          'Время шлюза должно быть синхронизировано (NTP).'
                      : widget.aquarium.smartBackend == 'off'
                          ? 'Умный дом для этого аквариума выключен '
                              '(настройки «Умный дом»). Привязки '
                              'сохранены, но не используются.'
                          : 'Entity ID выключателя нужен для управления светом '
                              'через Home Assistant (лампочка на плитке '
                              'аквариума). Если светильник не подключён к '
                              'умному дому — оставьте поле пустым.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                if (_lights.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Светильники не добавлены.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  ..._lights.asMap().entries.map((item) {
                    final index = item.key;
                    final entry = item.value;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        color: colorScheme.surfaceContainerHighest,
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: entry.type,
                                      keyboardType: TextInputType.text,
                                      textInputAction: TextInputAction.next,
                                      textCapitalization:
                                          TextCapitalization.sentences,
                                      enableSuggestions: true,
                                      inputFormatters: const [
                                        UpperCaseFirstLetterFormatter(),
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Тип света',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 90,
                                    child: TextField(
                                      controller: entry.power,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      textInputAction: TextInputAction.next,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.allow(
                                          RegExp(r'[0-9.,]'),
                                        ),
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Вт',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    onPressed: () => _removeLight(index),
                                    tooltip: 'Удалить',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.redAccent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _timeField(
                                      label: 'Включение',
                                      value: entry.startTime,
                                      onTap: () => _pickTime(
                                        isStart: true,
                                        index: index,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _timeField(
                                      label: 'Выключение',
                                      value: entry.endTime,
                                      onTap: () => _pickTime(
                                        isStart: false,
                                        index: index,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (widget.aquarium.smartBackend != 'off')
                                _isSls
                                    ? Column(
                                        children: [
                                          TextField(
                                            controller: entry.slsDev,
                                            decoration: InputDecoration(
                                              labelText: 'Адрес устройства SLS',
                                              hintText: '0x00124b00...',
                                              border: const OutlineInputBorder(),
                                              isDense: true,
                                              suffixIcon: IconButton(
                                                onPressed: () =>
                                                    _pickLightDevice(entry),
                                                tooltip:
                                                    'Выбрать из списка устройств',
                                                icon: Icon(
                                                  Icons.list,
                                                  color: colorScheme.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          // Канал многоканального реле.
                                          TextField(
                                            controller: entry.slsChannel,
                                            decoration: InputDecoration(
                                              labelText:
                                                  'Канал реле (состояние)',
                                              hintText: 'state или state_l1',
                                              border: const OutlineInputBorder(),
                                              isDense: true,
                                              suffixIcon: IconButton(
                                                onPressed: () =>
                                                    _pickChannel(entry),
                                                tooltip: 'Выбрать канал',
                                                icon: Icon(
                                                  Icons.tune,
                                                  color: colorScheme.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                Icons.signal_cellular_alt,
                                                size: 14,
                                                color:
                                                    colorScheme.onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Сигнал: ${_signal[entry] ?? '—'}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                              const Spacer(),
                                              IconButton(
                                                onPressed: () =>
                                                    _refreshSignal(entry),
                                                tooltip: 'Обновить сигнал',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                icon: Icon(
                                                  Icons.refresh,
                                                  size: 16,
                                                  color: colorScheme.primary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      )
                                    : TextField(
                                        controller: entry.switchEntity,
                                        decoration: const InputDecoration(
                                          labelText: 'Entity ID выключателя',
                                          hintText: 'switch.aquarium_light',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                const SizedBox(height: 8),

                OutlinedButton.icon(
                  onPressed: _addLight,
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить свет'),
                ),
              ],
            ),
    );
  }
}

class _LightEntry {
  String? id;

  final TextEditingController type;
  final TextEditingController power;
  final TextEditingController switchEntity;
  final TextEditingController slsDev;
  final TextEditingController slsChannel;

  String startTime;
  String endTime;

  /// Снимок значений на момент загрузки — чтобы не перезаписывать
  /// cron на шлюзе при сохранении без изменений.
  final String origStartTime;
  final String origEndTime;
  final String origSlsDev;
  final String origSlsChannel;
  final bool isNew;

  bool _disposed = false;

  _LightEntry({
    this.id,
    String typeText = '',
    String powerText = '',
    String switchEntityText = '',
    String slsDevText = '',
    String slsChannelText = 'state',
    this.startTime = '08:00',
    this.endTime = '20:00',
    String? origStartTime,
    String? origEndTime,
    this.origSlsDev = '',
    String? origSlsChannel,
    this.isNew = false,
  })  : type = TextEditingController(text: typeText),
        power = TextEditingController(text: powerText),
        switchEntity = TextEditingController(text: switchEntityText),
        slsDev = TextEditingController(text: slsDevText),
        slsChannel = TextEditingController(text: slsChannelText),
        origStartTime = origStartTime ?? startTime,
        origEndTime = origEndTime ?? endTime,
        origSlsChannel = origSlsChannel ?? slsChannelText;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    type.dispose();
    power.dispose();
    switchEntity.dispose();
    slsDev.dispose();
    slsChannel.dispose();
  }
}

String _formatOptionalNumber(double? value) {
  if (value == null || value == 0) return '';
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}