// lib/screens/tabs/forms/hydrobiont_form.dart
import 'package:material_ui/material_ui.dart';
import '../../../core/app_theme.dart';
import '../../../core/catalog.dart';
import '../../../core/hydrobiont_reasons.dart';
import '../../../database/app_database.dart';
import '../../../widgets/form_helpers.dart';
import '../../../widgets/hydrobiont_icons/hydrobiont_glyph.dart';
import '../../../widgets/hydrobiont_icons/hydrobiont_reason_glyph.dart';
import '../../../widgets/type_picker.dart';
import '../../../widgets/wizard_form_sheet.dart';

class HydrobiontForm extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final Hydrobiont? existing;
  final WizardFormController wizard;

  /// Предзаполнение при вызове из карточки вида:
  /// тип, название и действие известны заранее.
  final String? presetType;
  final String? presetSpecies;
  final String? presetAction;

  const HydrobiontForm({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.wizard,
    this.existing,
    this.presetType,
    this.presetSpecies,
    this.presetAction,
  });

  @override
  State<HydrobiontForm> createState() => _HydrobiontFormState();
}

enum _HydrobiontStep {
  type,
  details,
}

class _HydrobiontFormState extends State<HydrobiontForm> {
  late _HydrobiontStep _step;
  late String _hType;
  late String _action;
  late String _reason;

  late final TextEditingController _species = TextEditingController(
    text: widget.existing?.species ?? widget.presetSpecies ?? '',
  );
  late final TextEditingController _qty = TextEditingController(
    text: widget.existing?.quantity.toString() ?? '1',
  );

  final FocusNode _speciesFocus = FocusNode();
  final FocusNode _qtyFocus = FocusNode();

  late DateTime _date;

  bool get _speciesPrefilled =>
      widget.existing == null && (widget.presetSpecies ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _date = widget.existing?.actionDate ?? DateTime.now();
    _action = widget.existing?.action ?? widget.presetAction ?? 'added';
    _reason = widget.existing != null
        ? normalizeReason(widget.existing!.reason, _action)
        : defaultReasonForAction(_action);
    _hType = widget.existing?.hydrobiontType ?? widget.presetType ?? '';

    _step = _hType.isEmpty ? _HydrobiontStep.type : _HydrobiontStep.details;

    if (_step == _HydrobiontStep.details) {
      _enterDetails();
    } else {
      widget.wizard.expectKeyboard(false);
    }
  }

  @override
  void dispose() {
    _species.dispose();
    _qty.dispose();
    _speciesFocus.dispose();
    _qtyFocus.dispose();
    super.dispose();
  }

  void _enterDetails() {
    widget.wizard.expectKeyboard(true);
    // Если название уже подставлено — сразу вводим количество.
    requestFocusLater(context, _speciesPrefilled ? _qtyFocus : _speciesFocus);
  }

  void _goToTypeStep() {
    widget.wizard.expectKeyboard(false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = _HydrobiontStep.type;
    });
  }

  void _selectType(String type) {
    setState(() {
      _hType = type;
      _step = _HydrobiontStep.details;
    });
    _enterDetails();
  }

  Future<void> _save() async {
    final quantity = int.tryParse(_qty.text.trim()) ?? 0;
    final species = _species.text.trim();
    if (species.isEmpty || quantity == 0) return;

    await widget.db.saveHydrobiont(
      widget.aquariumId,
      widget.existing?.id,
      species,
      quantity,
      _action,
      _hType,
      _date,
      reason: _reason,
    );

    if (mounted) {
      // ВОЗВРАЩАЕМ ДАТУ СОЗДАНИЯ ЗАПИСИ ДЛЯ ПЕРЕКЛЮЧЕНИЯ ВКЛАДКИ
      Navigator.pop(context, _date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (_step == _HydrobiontStep.type) {
      return WizardTypeStep(
        title: 'Выберите тип обитателя',
        options: [
          for (final type in Catalog.hydrobiontTypes)
            WizardTypeOption(
              id: type,
              label: type,
              leading: HydrobiontGlyph(
                type: type,
                color: colorScheme.primary,
                size: 24,
              ),
              plainText: true,
            ),
        ],
        onSelect: (option) => _selectType(option.id),
      );
    }

    return SingleChildScrollView(
      child: FormBody(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _hType,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                onPressed: _goToTypeStep,
                tooltip: 'Изменить тип',
                icon: Icon(
                  Icons.edit,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
          LabeledTextField(
            controller: _species,
            focusNode: _speciesFocus,
            label: 'Название',
          ),
          NumberFormField(
            controller: _qty,
            focusNode: _qtyFocus,
            label: 'Количество',
            decimal: false, // Целые числа для количества
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'added', label: Text('Посажено')),
              ButtonSegment(value: 'removed', label: Text('Убрано')),
            ],
            selected: {_action},
            onSelectionChanged: (s) => setState(() {
              _action = s.first;
              // Причина всегда из набора своего направления.
              _reason = defaultReasonForAction(_action);
            }),
          ),
          // Причина движения: два варианта, зависят от направления.
          Builder(builder: (context) {
            final dark = colorScheme.brightness == Brightness.dark;
            final positive =
                dark ? AppColors.positiveDark : AppColors.positiveLight;
            final negative =
                dark ? AppColors.negativeDark : AppColors.negativeLight;
            return SegmentedButton<String>(
              segments: [
                for (final r in reasonsForAction(_action))
                  ButtonSegment(
                    value: r.code,
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HydrobiontReasonGlyph(
                          reason: r.code,
                          color: r.incoming ? positive : negative,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            r.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              selected: {_reason},
              onSelectionChanged: (s) => setState(() => _reason = s.first),
              style: SegmentedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                textStyle: const TextStyle(fontSize: 12),
              ),
            );
          }),
          // Сохранение — в строке с датой, справа.
          Row(
            children: [
              Expanded(
                child: FormDateTimeField(
                  label: 'Дата',
                  value: _date,
                  onChanged: (d) => setState(() => _date = d),
                ),
              ),
              IconButton(
                onPressed: _save,
                tooltip: 'Сохранить',
                icon: Icon(
                  Icons.save,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}