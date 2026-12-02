// lib/screens/aquarium_lights_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../database/app_database.dart';
import '../widgets/form_helpers.dart';

/// Экран настроек освещения аквариума: тип светильника, мощность,
/// время включения/выключения и привязка выключателя Home Assistant.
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

  @override
  void initState() {
    super.initState();
    _loadLights();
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
          ),
        )
        .toList();

    setState(() {
      _lights = entries;
      _isLoading = false;
    });
  }

  void _addLight() {
    setState(() {
      _lights.add(_LightEntry());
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

        // Явно записываем привязку выключателя.
        // Пустое поле = привязка снята (запишется null).
        await widget.db.updateLightSwitch(
          savedId,
          _emptyToNull(entry.switchEntity),
        );

        keptLightIds.add(savedId);
      }

      final oldLights = await widget.db.lightsOf(widget.aquarium.id);
      for (final light in oldLights) {
        if (!keptLightIds.contains(light.id)) {
          await widget.db.removeLight(light.id);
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
                  'Entity ID выключателя нужен для управления светом через '
                  'Home Assistant (лампочка на плитке аквариума). '
                  'Если светильник не подключён к умному дому — '
                  'оставьте поле пустым.',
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
                              TextField(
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

  String startTime;
  String endTime;

  bool _disposed = false;

  _LightEntry({
    this.id,
    String typeText = '',
    String powerText = '',
    String switchEntityText = '',
    this.startTime = '08:00',
    this.endTime = '20:00',
  })  : type = TextEditingController(text: typeText),
        power = TextEditingController(text: powerText),
        switchEntity = TextEditingController(text: switchEntityText);

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    type.dispose();
    power.dispose();
    switchEntity.dispose();
  }
}

String _formatOptionalNumber(double? value) {
  if (value == null || value == 0) return '';
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}