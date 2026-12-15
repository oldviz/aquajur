import 'package:material_ui/material_ui.dart';
import '../../../database/app_database.dart';
import '../../../widgets/form_helpers.dart';
import '../../../widgets/type_label.dart';
import '../../../widgets/type_picker.dart';
import '../../../widgets/wizard_form_sheet.dart';

// ── Раскладка формы УДО: правьте значения под себя ─────────────────
// Относительные ширины полей — доли свободного места в строке
// (после вычета кнопок и промежутка). 1:2 = «Всего» вдвое уже.
const int _kTotalFlex = 4;
const int _kDosageFlex = 5;
// Шрифт метки ВНУТРИ поля (пока поле пустое и не в фокусе).
const double _kFieldLabelFontSize = 10;
// Шрифт подписи «Объём аквариума» под полями.
const double _kVolumeCaptionFontSize = 11;
// Кнопки действий в строке полей: размер иконки и отступ вокруг неё
// (тап-зона = иконка + 2×отступ).
const double _kActionIconSize = 24;
const EdgeInsets _kActionPadding = EdgeInsets.all(4);
// Промежуток между полями.
const double _kFieldGap = 20;
// Тексты меток полей.
const String _kTotalLabel = 'Всего';
const String _kDosageLabel = 'Дозировка (мг/л)';
// Знаков после запятой в обоих полях (пересчёт и калькулятор).
const int _kValueDecimals = 1;
// ───────────────────────────────────────────────────────────────────

class FertilizerForm extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final int aquariumVolume;
  final FertilizerApplication? existing;
  final WizardFormController wizard;

  const FertilizerForm({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.aquariumVolume,
    required this.wizard,
    this.existing,
  });

  @override
  State<FertilizerForm> createState() => _FertilizerFormState();
}

enum _FertilizerStep {
  type,
  details,
}

class _FertilizerFormState extends State<FertilizerForm> {
  late _FertilizerStep _step;
  late String? _typeId;
  String? _typeName;

  late final TextEditingController _dosage = TextEditingController(
    text: widget.existing == null
        ? ''
        : widget.existing!.dosage.toStringAsFixed(_kValueDecimals),
  );
  late final TextEditingController _total = TextEditingController(
    text: widget.existing == null
        ? ''
        : widget.existing!.totalAmount.toStringAsFixed(_kValueDecimals),
  );

  final FocusNode _dosageFocus = FocusNode();
  final FocusNode _totalFocus = FocusNode();

  late DateTime _date;
  bool _isUpdating = false;

  @override
  void initState() {
    super.initState();
    _date = widget.existing?.actionDate ?? DateTime.now();
    _typeId = widget.existing?.fertilizerTypeId;
    _step = widget.existing == null
        ? _FertilizerStep.type
        : _FertilizerStep.details;

    _dosage.addListener(_onDosageChanged);
    _total.addListener(_onTotalChanged);

    if (_step == _FertilizerStep.details) {
      if (_typeId == null) {
        _step = _FertilizerStep.type;
        widget.wizard.expectKeyboard(false);
      } else {
        _enterDetails();
        _resolveTypeName();
      }
    } else {
      widget.wizard.expectKeyboard(false);
    }
  }

  @override
  void dispose() {
    _dosage.removeListener(_onDosageChanged);
    _total.removeListener(_onTotalChanged);
    _dosage.dispose();
    _total.dispose();
    _dosageFocus.dispose();
    _totalFocus.dispose();
    super.dispose();
  }

  void _enterDetails() {
    widget.wizard.expectKeyboard(true);
    requestFocusLater(context, _totalFocus);
  }

  void _goToTypeStep() {
    widget.wizard.expectKeyboard(false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = _FertilizerStep.type;
    });
  }

  void _selectType(String id, String name) {
    setState(() {
      _typeId = id;
      _typeName = name;
      _step = _FertilizerStep.details;
    });
    _enterDetails();
  }

  Future<void> _resolveTypeName() async {
    final typeId = _typeId;
    if (typeId == null) {
      _goToTypeStep();
      return;
    }
    final types = await widget.db.watchFertilizerTypes().first;
    String? name;
    for (final type in types) {
      if (type.id == typeId) {
        name = type.name;
        break;
      }
    }
    if (!mounted) return;
    if (name == null) {
      _goToTypeStep();
      return;
    }
    setState(() {
      _typeName = name;
    });
  }

  /// Показывает диалог ввода параметров для расчета ДОЗИРОВКИ (мг/мл)
  void _showCalculatorDialog() {
    final TextEditingController refDoseController = TextEditingController();
    final TextEditingController refVolController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Калькулятор дозы'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: refDoseController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Рекомендуемая доза',
                  hintText: 'Например: 10',
                  suffixText: 'мг или мл', // Единица измерения всего вещества
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refVolController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Базовый объем',
                  hintText: 'На сколько литров эта доза?',
                  suffixText: 'л',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ваш аквариум: ${widget.aquariumVolume} л',
                style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final doseStr = refDoseController.text.replaceAll(',', '.');
                final volStr = refVolController.text.replaceAll(',', '.');
                final refDose = double.tryParse(doseStr);
                final refVol = double.tryParse(volStr);

                if (refDose != null && refVol != null && refVol > 0) {
                  // ФОРМУЛА: сколько ВЕЩЕСТВА нужно на мой объём?
                  // Пример: 10 мг на 100 л. Мой объём 250 л.
                  // Расчёт: (10 / 100) * 250 = 25 мг.
                  final calculatedTotalAmount =
                      (refDose / refVol) * widget.aquariumVolume;

                  // 1. Записываем результат в поле "Всего".
                  _total.text =
                      calculatedTotalAmount.toStringAsFixed(_kValueDecimals);

                  // 2. Явный расчёт дозировки (мг/л): Всего / Объём.
                  final calculatedDosagePerLiter =
                      calculatedTotalAmount / widget.aquariumVolume;
                  _dosage.text = calculatedDosagePerLiter
                      .toStringAsFixed(_kValueDecimals);
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Введите корректные числа')),
                  );
                }
                Navigator.pop(ctx);
              },
              child: const Text('Рассчитать'),
            ),
          ],
        );
      },
    ).then((_) {
      refDoseController.dispose();
      refVolController.dispose();
    });
  }

  Future<void> _addType() async {
    final name = await showNewNameDialog(
      context,
      title: 'Новое удобрение',
      hint: 'Формат: Fe: Железо',
    );
    if (name == null) return;
    final id = await widget.db.addFertilizerType(name);
    if (id.isEmpty) return;
    _selectType(id, name);
  }

  void _onDosageChanged() {
    if (_isUpdating) return;
    _isUpdating = true;
    final dosage = parseDouble(_dosage.text);
    if (dosage != null && dosage > 0) {
      final total = dosage * widget.aquariumVolume;
      _total.text = total.toStringAsFixed(_kValueDecimals);
    } else {
      _total.text = '';
    }
    _isUpdating = false;
  }

  void _onTotalChanged() {
    if (_isUpdating) return;
    _isUpdating = true;
    final total = parseDouble(_total.text);
    if (total != null && total > 0 && widget.aquariumVolume > 0) {
      final dosage = total / widget.aquariumVolume;
      _dosage.text = dosage.toStringAsFixed(_kValueDecimals);
    } else {
      _dosage.text = '';
    }
    _isUpdating = false;
  }

  Future<void> _save() async {
    final typeId = _typeId;
    final dosage = parseDouble(_dosage.text);
    final total = parseDouble(_total.text);
    if (typeId == null || dosage == null || total == null) return;

    await widget.db.saveFertilizer(
      widget.aquariumId,
      widget.existing?.id,
      typeId,
      dosage,
      total,
      _date,
    );

    if (mounted) {
      // ВОЗВРАЩАЕМ ДАТУ СОЗДАНИЯ ЗАПИСИ ДЛЯ ПЕРЕКЛЮЧЕНИЯ ВКЛАДКИ
      Navigator.pop(context, _date);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_step == _FertilizerStep.type) {
      return StreamBuilder<List<FertilizerType>>(
        stream: widget.db.watchFertilizerTypes(),
        builder: (_, snapshot) {
          final types = snapshot.data ?? [];
          final isLoading =
              snapshot.connectionState == ConnectionState.waiting &&
                  types.isEmpty;

          return WizardTypeStep(
            title: 'Выберите удобрение',
            loading: isLoading,
            emptyMessage: 'Типов удобрений пока нет',
            allowCreateNew: true,
            onCreateNew: _addType,
            options: [
              for (final type in types)
                WizardTypeOption(
                  id: type.id,
                  label: type.name,
                ),
            ],
            onSelect: (option) => _selectType(option.id, option.label),
          );
        },
      );
    }

    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      child: FormBody(
        children: [
          // Тип — на всю ширину; действия переехали в строку полей.
          TypeDropdownItem(
            label: _typeName ?? 'Загрузка…',
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: _kTotalFlex,
                    child: NumberFormField(
                      controller: _total,
                      focusNode: _totalFocus,
                      label: _kTotalLabel,
                      decimal: true,
                      labelFontSize: _kFieldLabelFontSize,
                    ),
                  ),
                  const SizedBox(width: _kFieldGap),
                  Expanded(
                    flex: _kDosageFlex,
                    child: NumberFormField(
                      controller: _dosage,
                      focusNode: _dosageFocus,
                      label: _kDosageLabel,
                      decimal: true,
                      labelFontSize: _kFieldLabelFontSize,
                    ),
                  ),
                  _actionButton(
                    icon: Icons.calculate_outlined,
                    tooltip: 'Калькулятор дозировки',
                    onPressed: _showCalculatorDialog,
                  ),
                  _actionButton(
                    icon: Icons.edit,
                    tooltip: 'Изменить тип',
                    onPressed: _goToTypeStep,
                  ),
                  _actionButton(
                    icon: Icons.save,
                    tooltip: 'Сохранить',
                    onPressed: _save,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // Подпись отдельной строкой — не ограничена шириной
              // поля и не обрезается.
              Text(
                'Объём аквариума: ${widget.aquariumVolume} л',
                style: TextStyle(
                  fontSize: _kVolumeCaptionFontSize,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          FormDateTimeField(
            label: 'Дата',
            value: _date,
            onChanged: (d) => setState(() => _date = d),
          ),
        ],
      ),
    );
  }

  /// Компактная кнопка действия в строке полей: размер задают
  /// константы в начале файла (без минимальной зоны IconButton).
  Widget _actionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: _kActionPadding,
          child: Icon(
            icon,
            size: _kActionIconSize,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}