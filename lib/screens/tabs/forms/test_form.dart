// lib/screens/tabs/forms/test_form.dart
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../database/app_database.dart';
import '../../../services/test_visibility_service.dart';
import '../../../services/uhe_engine.dart';
import '../../../widgets/form_helpers.dart';
import '../../../widgets/type_label.dart';
import '../../../widgets/type_picker.dart';
import '../../../widgets/wizard_form_sheet.dart';
import '../../test_manager_screen.dart';
import '../../uhe_timer_screen.dart';
import '../../gh_titration_screen.dart';
import '../../kh_titration_screen.dart';
import '../../ca_titration_screen.dart';
import '../../mg_titration_screen.dart';

class TestForm extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final WaterTest? existing;
  final String? presetTypeId;
  final WizardFormController wizard;

  const TestForm({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.wizard,
    this.existing,
    this.presetTypeId,
  });

  @override
  State<TestForm> createState() => _TestFormState();
}

enum _TestStep { type, details }

class _TestFormState extends State<TestForm> {
  late _TestStep _step;
  late String? _typeId;
  String? _typeName;

  late final TextEditingController _value = TextEditingController(
    text: widget.existing?.value ?? '',
  );
  final FocusNode _valueFocus = FocusNode();
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    _date = widget.existing?.testDate ?? DateTime.now();
    _typeId = widget.existing?.testTypeId ?? widget.presetTypeId;

    final isCreateWithoutPreset =
        widget.existing == null && widget.presetTypeId == null;
    _step = isCreateWithoutPreset ? _TestStep.type : _TestStep.details;

    if (_step == _TestStep.details) {
      if (_typeId == null) {
        _step = _TestStep.type;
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
    _value.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  void _enterDetails() {
    widget.wizard.expectKeyboard(true);
    requestFocusLater(context, _valueFocus);
  }

  void _goToTypeStep() {
    widget.wizard.expectKeyboard(false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = _TestStep.type;
    });
  }

  void _selectType(String id, String name) {
    setState(() {
      _typeId = id;
      _typeName = name;
      _step = _TestStep.details;
    });
    _enterDetails();
  }

  Future<void> _resolveTypeName() async {
    final typeId = _typeId;
    if (typeId == null) {
      _goToTypeStep();
      return;
    }
    final types = await widget.db.watchTestTypes().first;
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

  Future<void> _addType() async {
    final name = await showNewNameDialog(
      context,
      title: 'Новый тип теста',
      hint: 'Формат: NH: Аммиак / Аммоний',
    );
    if (name == null) return;
    final id = await widget.db.addTestType(name);
    if (id.isEmpty) return;
    if (mounted) {
      context.read<TestVisibilityService>().setVisible(id, true);
    }
    _selectType(id, name);
  }

  void _openTestManager() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TestManagerScreen(db: widget.db)),
    );
    if (mounted) setState(() {});
  }

  Future<double?> _pushScreen(Widget screen) async {
    // Клавиатура убирается до перехода: иначе новый экран сначала
    // сжимается её высотой и «дорисовывает» нижнюю часть с задержкой.
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Navigator.push<double>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    // После возврата из калькулятора фокус на поле результата
    // не восстанавливается сам (мы сняли его перед переходом).
    if (mounted) {
      requestFocusLater(context, _valueFocus);
    }
    return result;
  }

  void _applyResult(double? value, int decimals) {
    if (value == null || !mounted) return;
    setState(() {
      _value.text = value.toStringAsFixed(decimals);
    });
  }

  Future<void> _launchUheTest() async {
    final typeName = _typeName;
    if (typeName == null) return;

    final key = UheEngine.resolveKey(typeName);
    if (key == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Для теста "$typeName" нет калькулятора')),
      );
      return;
    }

    // === ТИТРОВАНИЕ ===
    switch (key) {
      case 'GH':
        _applyResult(
          await _pushScreen(GhTitrationScreen(
            testName: typeName,
            onResultSelected: (_) {},
          )),
          1,
        );
        return;

      case 'KH':
        _applyResult(
          await _pushScreen(KhTitrationScreen(
            testName: typeName,
            onResultSelected: (_) {},
          )),
          1,
        );
        return;

      case 'CA':
        _applyResult(
          await _pushScreen(CaTitrationScreen(testName: typeName)),
          0,
        );
        return;

      case 'MG':
        _applyResult(
          await _pushScreen(MgTitrationScreen(
            db: widget.db,
            aquariumId: widget.aquariumId,
            testName: typeName,
          )),
          0,
        );
        return;
    }

    // === ЦВЕТОВЫЕ ТЕСТЫ И МУТНОСТЬ (калий) ===
    _applyResult(
      await _pushScreen(UheTimerScreen(
        testName: typeName,
        testKey: key,
        onComplete: (double val) => _applyResult(val, 2),
      )),
      2,
    );
  }

  Future<void> _save() async {
    final typeId = _typeId;
    final value = _value.text.trim();
    if (typeId == null || value.isEmpty) return;

    await widget.db.saveTest(
      widget.aquariumId,
      widget.existing?.id,
      typeId,
      value,
      _date,
    );

    if (mounted) {
      Navigator.pop(context, _date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibility = context.watch<TestVisibilityService>();

    if (_step == _TestStep.type) {
      return StreamBuilder<List<TestType>>(
        stream: widget.db.watchTestTypes(),
        builder: (_, snapshot) {
          final allTypes = snapshot.data ?? [];
          final filteredTypes = allTypes.where((t) {
            return visibility.isVisible(t.id) || t.id == _typeId;
          }).toList();

          final isLoading =
              snapshot.connectionState == ConnectionState.waiting &&
                  allTypes.isEmpty;

          return WizardTypeStep(
            title: 'Выберите тип теста',
            loading: isLoading,
            emptyMessage: 'Нет доступных тестов',
            allowCreateNew: true,
            onCreateNew: _addType,
            onOpenManager: _openTestManager,
            options: [
              for (final type in filteredTypes)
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
      // Отступы контента задаёт панель окна (одинаковые со всех сторон).
      padding: EdgeInsets.zero,
      child: FormBody(
        children: [
          Row(
            children: [
              Expanded(
                child: TypeDropdownItem(
                  label: _typeName ?? 'Загрузка…',
                  codeWidth: null,
                ),
              ),
              // Малозаметный крестик закрытия окна: цвет посередине
              // между основным и фоном панели.
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Закрыть',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: const EdgeInsets.all(4),
                icon: Icon(
                  Icons.close,
                  size: 20,
                  color: Color.lerp(
                    colorScheme.onSurfaceVariant,
                    colorScheme.surface,
                    0.5,
                  ),
                ),
              ),
            ],
          ),
          // Поле результата занимает всю свободную ширину до кнопок.
          Row(
            children: [
              Expanded(
                child: NumberFormField(
                  controller: _value,
                  focusNode: _valueFocus,
                  label: 'Результат',
                  decimal: true,
                ),
              ),
              IconButton(
                onPressed: _launchUheTest,
                tooltip: 'Калькулятор теста',
                icon: Icon(
                  Icons.science_outlined,
                  color: colorScheme.secondary,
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
          FormDateTimeField(
            label: 'Дата',
            value: _date,
            onChanged: (d) => setState(() => _date = d),
          ),
        ],
      ),
    );
  }
}