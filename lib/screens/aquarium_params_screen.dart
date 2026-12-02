// lib/screens/aquarium_params_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../core/util.dart';
import '../database/app_database.dart';

/// Экран физических параметров аквариума: размеры, объём, стекло,
/// воздушный зазор и грунт. Сохраняет только эти поля — остальные
/// данные аквариума не трогаются.
class AquariumParamsScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;

  const AquariumParamsScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<AquariumParamsScreen> createState() => _AquariumParamsScreenState();
}

class _AquariumParamsScreenState extends State<AquariumParamsScreen> {
  final FocusNode _lFocus = FocusNode();
  final FocusNode _wFocus = FocusNode();
  final FocusNode _hFocus = FocusNode();
  final FocusNode _volumeFocus = FocusNode();
  final FocusNode _glassFocus = FocusNode();
  final FocusNode _gapFocus = FocusNode();
  final FocusNode _soilHeightFocus = FocusNode();
  final FocusNode _soilFactorFocus = FocusNode();

  late final TextEditingController _l =
      TextEditingController(text: _fmt(widget.aquarium.lengthCm));
  late final TextEditingController _w =
      TextEditingController(text: _fmt(widget.aquarium.widthCm));
  late final TextEditingController _h =
      TextEditingController(text: _fmt(widget.aquarium.heightCm));
  late final TextEditingController _volume =
      TextEditingController(text: widget.aquarium.volume.toString());
  late final TextEditingController _glass =
      TextEditingController(text: _fmt(widget.aquarium.glassThicknessMm));
  late final TextEditingController _gap =
      TextEditingController(text: _fmt(widget.aquarium.airGapCm));
  late final TextEditingController _soilHeight =
      TextEditingController(text: _fmt(widget.aquarium.substrateHeightCm));
  late final TextEditingController _soilFactor = TextEditingController(
      text: _fmt(widget.aquarium.substrateDisplacementFactor));

  bool _isSaving = false;

  @override
  void dispose() {
    _lFocus.dispose();
    _wFocus.dispose();
    _hFocus.dispose();
    _volumeFocus.dispose();
    _glassFocus.dispose();
    _gapFocus.dispose();
    _soilHeightFocus.dispose();
    _soilFactorFocus.dispose();
    _l.dispose();
    _w.dispose();
    _h.dispose();
    _volume.dispose();
    _glass.dispose();
    _gap.dispose();
    _soilHeight.dispose();
    _soilFactor.dispose();
    super.dispose();
  }

  static String _fmt(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  double? _parse(String? value) {
    final normalized = (value ?? '').trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  void _error(String message, FocusNode node) {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
    node.requestFocus();
  }

  void _calculateVolume() {
    final length = _parse(_l.text);
    final width = _parse(_w.text);
    final height = _parse(_h.text);
    final glass = _parse(_glass.text) ?? 5.0;
    final gap = _parse(_gap.text) ?? 3.0;
    final soilH = _parse(_soilHeight.text) ?? 0.0;
    final soilF = _parse(_soilFactor.text) ?? 0.65;

    if (length == null || length <= 0) {
      _error('Укажите длину', _lFocus);
      return;
    }
    if (width == null || width <= 0) {
      _error('Укажите ширину', _wFocus);
      return;
    }
    if (height == null || height <= 0) {
      _error('Укажите высоту', _hFocus);
      return;
    }
    if (glass < 0) {
      _error('Толщина стекла не может быть отрицательной', _glassFocus);
      return;
    }
    if (gap < 0) {
      _error('Зазор не может быть отрицательным', _gapFocus);
      return;
    }
    if (soilH < 0) {
      _error('Высота грунта не может быть отрицательной', _soilHeightFocus);
      return;
    }
    if (soilF < 0 || soilF > 1) {
      _error('Коэффициент грунта должен быть от 0 до 1', _soilFactorFocus);
      return;
    }

    final netVol = calculateNetVolume(
      lengthCm: length,
      widthCm: width,
      heightCm: height,
      glassThicknessMm: glass,
      airGapCm: gap,
      substrateHeightCm: soilH,
      substrateDisplacementFactor: soilF,
    );

    if (netVol <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Получившийся объём воды меньше 1 литра'),
        ),
      );
      return;
    }

    _volume.text = netVol.toInt().toString();
  }

  Future<void> _save() async {
    if (_isSaving) return;

    final length = _parse(_l.text);
    final width = _parse(_w.text);
    final height = _parse(_h.text);

    if (length == null || length <= 0) {
      _error('Укажите длину', _lFocus);
      return;
    }
    if (width == null || width <= 0) {
      _error('Укажите ширину', _wFocus);
      return;
    }
    if (height == null || height <= 0) {
      _error('Укажите высоту', _hFocus);
      return;
    }

    final volume = int.tryParse(_volume.text.trim());
    if (volume == null || volume <= 0) {
      _error('Укажите объём', _volumeFocus);
      return;
    }

    final glass = _parse(_glass.text);
    if (glass != null && glass < 0) {
      _error('Толщина стекла не может быть отрицательной', _glassFocus);
      return;
    }
    final gap = _parse(_gap.text);
    if (gap != null && gap < 0) {
      _error('Зазор не может быть отрицательным', _gapFocus);
      return;
    }
    final soilH = _parse(_soilHeight.text);
    if (soilH != null && soilH < 0) {
      _error('Высота грунта не может быть отрицательной', _soilHeightFocus);
      return;
    }
    final soilF = _parse(_soilFactor.text);
    if (soilF != null && (soilF < 0 || soilF > 1)) {
      _error('Коэффициент грунта должен быть от 0 до 1', _soilFactorFocus);
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSaving = true);

    try {
      await widget.db.updateAquariumParams(
        widget.aquarium.id,
        volume: volume,
        l: length,
        w: width,
        h: height,
        glassThicknessMm: glass ?? 5.0,
        airGapCm: gap ?? 3.0,
        substrateHeightCm: soilH ?? 0.0,
        substrateDisplacementFactor: soilF ?? 0.65,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Параметры сохранены')),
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

  Widget _field({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    bool digitsOnly = false,
    String? helperText,
  }) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: digitsOnly
          ? TextInputType.number
          : const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        if (digitsOnly)
          FilteringTextInputFormatter.digitsOnly
        else
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      ],
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('Параметры: ${widget.aquarium.name}'),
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
              'Пустые поля при сохранении получают значения по умолчанию: '
              'стекло 5 мм, зазор 3 см, грунт 0 см, коэффициент 0.65.',
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),

            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _field(
                    controller: _l,
                    focusNode: _lFocus,
                    label: 'Длина, см',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _field(
                    controller: _w,
                    focusNode: _wFocus,
                    label: 'Ширина, см',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _field(
                    controller: _h,
                    focusNode: _hFocus,
                    label: 'Высота, см',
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
                      backgroundColor: colorScheme.surfaceContainerHighest,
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
                  child: _field(
                    controller: _glass,
                    focusNode: _glassFocus,
                    label: 'Стекло, мм',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _field(
                    controller: _gap,
                    focusNode: _gapFocus,
                    label: 'Зазор, см',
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
                    child: _field(
                      controller: _soilHeight,
                      focusNode: _soilHeightFocus,
                      label: 'Грунт, см',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: 'Коэфф. вытеснения:\n'
                        'Пропант/Гравий: ~0.65\n'
                        'Соил/Почва: ~0.25',
                    child: _field(
                      controller: _soilFactor,
                      focusNode: _soilFactorFocus,
                      label: 'Коэфф.',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            _field(
              controller: _volume,
              focusNode: _volumeFocus,
              label: 'Объём воды, л',
              digitsOnly: true,
              helperText: 'Рассчитывается кнопкой с калькулятором',
            ),
          ],
        ),
      ),
    );
  }
}