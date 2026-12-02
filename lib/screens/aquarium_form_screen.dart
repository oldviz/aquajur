// lib/screens/aquarium_form_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../database/app_database.dart';
import '../widgets/form_helpers.dart';
import '../core/util.dart'; // Для calculateNetVolume
import 'aquarium_ha_settings_screen.dart';
import 'aquarium_lights_screen.dart';
import 'aquarium_params_screen.dart';

class AquariumFormScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium? aquarium;

  const AquariumFormScreen({
    super.key,
    required this.db,
    this.aquarium,
  });

  @override
  State<AquariumFormScreen> createState() => _AquariumFormScreenState();
}

class _AquariumFormScreenState extends State<AquariumFormScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _lFocus = FocusNode();
  final FocusNode _wFocus = FocusNode();
  final FocusNode _hFocus = FocusNode();
  final FocusNode _volumeFocus = FocusNode();
  final FocusNode _glassFocus = FocusNode();
  final FocusNode _gapFocus = FocusNode();
  final FocusNode _soilHeightFocus = FocusNode();
  final FocusNode _soilFactorFocus = FocusNode();

  final GlobalKey<FormFieldState<String>> _volumeFieldKey =
      GlobalKey<FormFieldState<String>>();

  String? _currentKeyboardKind;
  bool _switchingKeyboard = false;

  /// Защита от повторного нажатия «Сохранить», пока идёт запись в БД.
  bool _isSaving = false;

  late final TextEditingController _name = TextEditingController(
    text: widget.aquarium?.name ?? '',
  );
  late final TextEditingController _volume = TextEditingController(
    text: widget.aquarium?.volume.toString() ?? '',
  );
  late final TextEditingController _l = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.lengthCm),
  );
  late final TextEditingController _w = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.widthCm),
  );
  late final TextEditingController _h = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.heightCm),
  );
  late final TextEditingController _glassThickness = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.glassThicknessMm ?? 5.0),
  );
  late final TextEditingController _airGap = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.airGapCm ?? 3.0),
  );
  late final TextEditingController _soilHeight = TextEditingController(
    text: _formatOptionalNumber(widget.aquarium?.substrateHeightCm ?? 0.0),
  );
  late final TextEditingController _soilFactor = TextEditingController(
    text: _formatOptionalNumber(
        widget.aquarium?.substrateDisplacementFactor ?? 0.65),
  );

  late DateTime? _launchDate;

  /// Актуальные данные аквариума (обновляются после экранов
  /// «Параметры», «Освещение» и «Настройки HA»).
  Aquarium? _currentAquariumData;

  @override
  void initState() {
    super.initState();
    _launchDate = widget.aquarium?.launchDate;
    _currentAquariumData = widget.aquarium;

    _bindKeyboardSwitch(_nameFocus, 'text');
    _bindKeyboardSwitch(_lFocus, 'number');
    _bindKeyboardSwitch(_wFocus, 'number');
    _bindKeyboardSwitch(_hFocus, 'number');
    _bindKeyboardSwitch(_volumeFocus, 'number');
    _bindKeyboardSwitch(_glassFocus, 'number');
    _bindKeyboardSwitch(_gapFocus, 'number');
    _bindKeyboardSwitch(_soilHeightFocus, 'number');
    _bindKeyboardSwitch(_soilFactorFocus, 'number');

    if (widget.aquarium == null) {
      requestFocusLater(context, _nameFocus);
    }
  }

  @override
  void dispose() {
    _nameFocus.dispose();
    _lFocus.dispose();
    _wFocus.dispose();
    _hFocus.dispose();
    _volumeFocus.dispose();
    _glassFocus.dispose();
    _gapFocus.dispose();
    _soilHeightFocus.dispose();
    _soilFactorFocus.dispose();

    _name.dispose();
    _volume.dispose();
    _l.dispose();
    _w.dispose();
    _h.dispose();
    _glassThickness.dispose();
    _airGap.dispose();
    _soilHeight.dispose();
    _soilFactor.dispose();
    super.dispose();
  }

  void _bindKeyboardSwitch(FocusNode node, String kind) {
    node.addListener(() {
      if (!node.hasFocus) return;
      if (_switchingKeyboard) return;

      if (_currentKeyboardKind == null) {
        _currentKeyboardKind = kind;
        return;
      }
      if (_currentKeyboardKind == kind) return;

      _switchingKeyboard = true;
      _currentKeyboardKind = kind;
      FocusManager.instance.primaryFocus?.unfocus();

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          _switchingKeyboard = false;
          return;
        }
        node.requestFocus();
        _switchingKeyboard = false;
      });
    });
  }

  double? _parseNumber(String? value) {
    final normalized = (value ?? '').trim().replaceAll(',', '.');
    if (normalized.isEmpty) {
      return null;
    }
    return double.tryParse(normalized);
  }

  String _capitalizeFirst(String value) {
    final match = RegExp(r'\S').firstMatch(value);
    if (match == null) {
      return value;
    }
    final index = match.start;
    final char = value[index];
    final upper = char.toUpperCase();
    if (char == upper) {
      return value;
    }
    return value.replaceRange(index, index + 1, upper);
  }

  void _showFieldError(String message, FocusNode node) {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
    requestFocusLater(context, node);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // Расчёт объёма с учётом стекла, зазора и грунта
  // (используется только при создании нового аквариума).
  void _calculateVolume() {
    final length = _parseNumber(_l.text);
    final width = _parseNumber(_w.text);
    final height = _parseNumber(_h.text);
    final thickness = _parseNumber(_glassThickness.text) ?? 5.0;
    final gap = _parseNumber(_airGap.text) ?? 3.0;
    final soilH = _parseNumber(_soilHeight.text) ?? 0.0;
    final soilF = _parseNumber(_soilFactor.text) ?? 0.65;

    if (length == null || length <= 0) {
      _showFieldError('Укажите длину', _lFocus);
      return;
    }
    if (width == null || width <= 0) {
      _showFieldError('Укажите ширину', _wFocus);
      return;
    }
    if (height == null || height <= 0) {
      _showFieldError('Укажите высоту', _hFocus);
      return;
    }
    if (thickness < 0) {
      _showFieldError(
          'Толщина стекла не может быть отрицательной', _glassFocus);
      return;
    }
    if (gap < 0) {
      _showFieldError('Зазор не может быть отрицательным', _gapFocus);
      return;
    }
    if (soilH < 0) {
      _showFieldError(
          'Высота грунта не может быть отрицательной', _soilHeightFocus);
      return;
    }
    if (soilF < 0 || soilF > 1) {
      _showFieldError(
          'Коэффициент грунта должен быть от 0 до 1', _soilFactorFocus);
      return;
    }

    final netVol = calculateNetVolume(
      lengthCm: length,
      widthCm: width,
      heightCm: height,
      glassThicknessMm: thickness,
      airGapCm: gap,
      substrateHeightCm: soilH,
      substrateDisplacementFactor: soilF,
    );

    if (netVol <= 0) {
      _toast('Получившийся объём воды меньше 1 литра');
      return;
    }

    _volume.text = netVol.toInt().toString();
    _volumeFieldKey.currentState?.didChange(_volume.text);
  }

  Future<void> _pickLaunchDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _launchDate ?? now,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 50, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _launchDate = picked;
    });
  }

  String _formatDate(DateTime? date) {
    if (date == null) {
      return 'Не указана';
    }
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  Future<void> _reloadAquariumData(String id) async {
    if (!mounted) return;
    final fresh = await widget.db.getAquariumById(id);
    if (fresh != null && mounted) {
      setState(() => _currentAquariumData = fresh);
    }
  }

  Future<void> _openParams() async {
    final current = _currentAquariumData;
    if (current == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AquariumParamsScreen(
          db: widget.db,
          aquarium: current,
        ),
      ),
    );
    await _reloadAquariumData(current.id);
  }

  Future<void> _openLights() async {
    final current = _currentAquariumData;
    if (current == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AquariumLightsScreen(
          db: widget.db,
          aquarium: current,
        ),
      ),
    );
    await _reloadAquariumData(current.id);
  }

  Future<void> _openHaSettings() async {
    final current = _currentAquariumData;
    if (current == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AquariumHaSettingsScreen(
          db: widget.db,
          aquarium: current,
        ),
      ),
    );
    await _reloadAquariumData(current.id);
  }

  Future<void> _save() async {
    if (_isSaving) return;

    // === НОВЫЙ АКВАРИУМ: создаём со всеми параметрами ===
    if (widget.aquarium == null) {
      final bool validated = _formKey.currentState?.validate() ?? false;
      if (!validated) {
        if (_name.text.trim().isEmpty) {
          _showFieldError('Укажите название', _nameFocus);
          return;
        }

        final length = _parseNumber(_l.text);
        final width = _parseNumber(_w.text);
        final height = _parseNumber(_h.text);

        if (length == null || length <= 0) {
          _showFieldError('Укажите длину', _lFocus);
          return;
        }
        if (width == null || width <= 0) {
          _showFieldError('Укажите ширину', _wFocus);
          return;
        }
        if (height == null || height <= 0) {
          _showFieldError('Укажите высоту', _hFocus);
          return;
        }

        final volume = int.tryParse(_volume.text.trim());
        if (volume == null || volume <= 0) {
          _showFieldError('Укажите объём', _volumeFocus);
          return;
        }

        final glass = _parseNumber(_glassThickness.text);
        if (glass != null && glass < 0) {
          _showFieldError(
              'Толщина стекла не может быть отрицательной', _glassFocus);
          return;
        }

        final gap = _parseNumber(_airGap.text);
        if (gap != null && gap < 0) {
          _showFieldError('Зазор не может быть отрицательным', _gapFocus);
          return;
        }

        final soilH = _parseNumber(_soilHeight.text);
        if (soilH != null && soilH < 0) {
          _showFieldError(
              'Высота грунта не может быть отрицательной', _soilHeightFocus);
          return;
        }

        final soilF = _parseNumber(_soilFactor.text);
        if (soilF != null && (soilF < 0 || soilF > 1)) {
          _showFieldError(
              'Коэффициент грунта должен быть от 0 до 1', _soilFactorFocus);
          return;
        }

        _showFieldError('Проверьте правильность заполнения полей', _nameFocus);
        return;
      }

      FocusManager.instance.primaryFocus?.unfocus();

      final name = _capitalizeFirst(_name.text.trim());
      final volume = int.tryParse(_volume.text.trim()) ?? 0;
      final length = _parseNumber(_l.text) ?? 0;
      final width = _parseNumber(_w.text) ?? 0;
      final height = _parseNumber(_h.text) ?? 0;

      // Пустое поле трактуем как значение по умолчанию.
      final thickness = _parseNumber(_glassThickness.text) ?? 5.0;
      final gap = _parseNumber(_airGap.text) ?? 3.0;
      final soilH = _parseNumber(_soilHeight.text) ?? 0.0;
      final soilF = _parseNumber(_soilFactor.text) ?? 0.65;

      if (name.isEmpty ||
          volume <= 0 ||
          length <= 0 ||
          width <= 0 ||
          height <= 0) {
        _showFieldError('Проверьте название, размеры и объём', _volumeFocus);
        return;
      }

      setState(() => _isSaving = true);
      try {
        await widget.db.createAquarium(
          name: name,
          volume: volume,
          l: length,
          w: width,
          h: height,
          launchDate: _launchDate,
          glassThicknessMm: thickness,
          airGapCm: gap,
          substrateHeightCm: soilH,
          substrateDisplacementFactor: soilF,
        );
        if (mounted) {
          _toast('Аквариум создан');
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
      return;
    }

    // === СУЩЕСТВУЮЩИЙ АКВАРИУМ ===
    // Сохраняем только название и дату запуска.
    // Параметры — на экране «Параметры аквариума»,
    // освещение — на экране «Настройки света»,
    // сервер и датчики — на экране «Настройки Home Assistant».
    if (_name.text.trim().isEmpty) {
      _showFieldError('Укажите название', _nameFocus);
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final name = _capitalizeFirst(_name.text.trim());
    final aquarium = widget.aquarium!;

    setState(() => _isSaving = true);
    try {
      await widget.db.updateAquariumCore(
        aquarium.id,
        name: name,
        launchDate: _launchDate,
      );

      // Перечитываем аквариум из БД, чтобы вернуть в экран аквариума
      // полностью свежие данные.
      final fresh = await widget.db.getAquariumById(aquarium.id);
      if (mounted) {
        _toast('Изменения сохранены');
        Navigator.pop(context, fresh);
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

  _QuietTextFormField _sizeField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required FormFieldValidator<String> validator,
  }) {
    return _QuietTextFormField(
      controller: controller,
      focusNode: focusNode,
      label: label,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      enableSuggestions: false,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      ],
      validator: validator,
    );
  }

  Widget _navButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required ColorScheme colorScheme,
  }) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.left,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colorScheme.primary,
              ),
            ),
          ),
          Icon(
            Icons.chevron_right,
            size: 20,
            color: colorScheme.primary,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isNew = widget.aquarium == null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isNew ? 'Новый аквариум' : 'Редактирование аквариума',
        ),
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
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.disabled,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            mq.viewInsets.bottom + 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _QuietTextFormField(
                controller: _name,
                focusNode: _nameFocus,
                label: 'Название',
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                enableSuggestions: true,
                inputFormatters: const [
                  UpperCaseFirstLetterFormatter(),
                ],
                validator: (_) {
                  if (_name.text.trim().isEmpty) {
                    return 'empty';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Поля параметров — только при создании нового аквариума.
              // У существующего они редактируются на отдельном экране.
              if (isNew) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: _sizeField(
                        controller: _l,
                        focusNode: _lFocus,
                        label: 'Длина, см',
                        validator: (_) {
                          final value = _parseNumber(_l.text);
                          if (value == null || value <= 0) {
                            return 'invalid';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sizeField(
                        controller: _w,
                        focusNode: _wFocus,
                        label: 'Ширина, см',
                        validator: (_) {
                          final value = _parseNumber(_w.text);
                          if (value == null || value <= 0) {
                            return 'invalid';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _sizeField(
                        controller: _h,
                        focusNode: _hFocus,
                        label: 'Высота, см',
                        validator: (_) {
                          final value = _parseNumber(_h.text);
                          if (value == null || value <= 0) {
                            return 'invalid';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 52,
                      height: 56,
                      child: IconButton(
                        onPressed: _calculateVolume,
                        tooltip: 'Рассчитать объём воды',
                        icon: const Icon(Icons.calculate, size: 24),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.expand(),
                        style: IconButton.styleFrom(
                          backgroundColor:
                              colorScheme.surfaceContainerHighest,
                          foregroundColor: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _QuietTextFormField(
                        controller: _glassThickness,
                        focusNode: _glassFocus,
                        label: 'Стекло, мм',
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.,]')),
                        ],
                        validator: (_) {
                          final val = _parseNumber(_glassThickness.text);
                          if (val != null && val < 0) return 'invalid';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QuietTextFormField(
                        controller: _airGap,
                        focusNode: _gapFocus,
                        label: 'Зазор, см',
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.,]')),
                        ],
                        validator: (_) {
                          final val = _parseNumber(_airGap.text);
                          if (val != null && val < 0) return 'invalid';
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: 'Толщина слоя грунта в см',
                        child: _QuietTextFormField(
                          controller: _soilHeight,
                          focusNode: _soilHeightFocus,
                          label: 'Грунт, см',
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]')),
                          ],
                          validator: (_) {
                            final val = _parseNumber(_soilHeight.text);
                            if (val != null && val < 0) return 'invalid';
                            return null;
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Коэфф. вытеснения:\n'
                            'Пропант/Гравий: ~0.65\n'
                            'Соил/Почва: ~0.25',
                        child: _QuietTextFormField(
                          controller: _soilFactor,
                          focusNode: _soilFactorFocus,
                          label: 'Коэфф.',
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]')),
                          ],
                          validator: (_) {
                            final val = _parseNumber(_soilFactor.text);
                            if (val != null && (val < 0 || val > 1)) {
                              return 'invalid';
                            }
                            return null;
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _QuietTextFormField(
                  key: _volumeFieldKey,
                  controller: _volume,
                  focusNode: _volumeFocus,
                  label: 'Объём воды, л',
                  helperText: 'Рассчитывается автоматически',
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  enableSuggestions: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  validator: (_) {
                    final value = int.tryParse(_volume.text.trim());
                    if (value == null || value <= 0) {
                      return 'invalid';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
              ],

              InkWell(
                onTap: _pickLaunchDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Дата запуска',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_formatDate(_launchDate)),
                      Icon(
                        Icons.calendar_today,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Кнопки отдельных экранов — только для существующего аквариума.
              if (!isNew) ...[
                _navButton(
                  icon: Icons.straighten,
                  label: 'Параметры аквариума',
                  onPressed: _openParams,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 8),
                _navButton(
                  icon: Icons.lightbulb,
                  label: 'Настройки света',
                  onPressed: _openLights,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 8),
                _navButton(
                  icon: Icons.home_work,
                  label: 'Настройки Home Assistant',
                  onPressed: _openHaSettings,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 24),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Текстовое поле, которое участвует в валидации формы,
/// но не показывает inline-ошибку под полем.
///
/// Это нужно, чтобы поле не прыгало по высоте при вводе/удалении текста.
class _QuietTextFormField extends FormField<String> {
  _QuietTextFormField({
    super.key,
    required TextEditingController controller,
    required String label,
    String? helperText,
    String? hintText,
    FocusNode? focusNode,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    bool enableSuggestions = false,
    super.validator,
  }) : super(
          initialValue: controller.text,
          builder: (FormFieldState<String> state) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              textCapitalization: textCapitalization,
              inputFormatters: inputFormatters,
              enableSuggestions: enableSuggestions,
              smartDashesType: enableSuggestions
                  ? SmartDashesType.enabled
                  : SmartDashesType.disabled,
              smartQuotesType: enableSuggestions
                  ? SmartQuotesType.enabled
                  : SmartQuotesType.disabled,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (value) => state.didChange(value),
              decoration: InputDecoration(
                labelText: label,
                helperText: helperText,
                hintText: hintText,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            );
          },
        );
}

String _formatOptionalNumber(double? value) {
  if (value == null || value == 0) {
    return '';
  }
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}