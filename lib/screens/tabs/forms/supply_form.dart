// lib/screens/tabs/forms/supply_form.dart
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/catalog.dart';
import '../../../core/util.dart';
import '../../../database/app_database.dart';
import '../../../services/reminder_engine.dart';
import '../../../widgets/form_helpers.dart';
import '../../../widgets/type_picker.dart';
import '../../../widgets/wizard_form_sheet.dart';
import '../../barcode_scan_screen.dart';

/// Форма запаса (корм, тест, лекарство…): одна запись = одна упаковка.
class SupplyForm extends StatefulWidget {
  final AppDatabase db;
  final Supply? existing;
  final WizardFormController wizard;

  const SupplyForm({
    super.key,
    required this.db,
    required this.wizard,
    this.existing,
  });

  @override
  State<SupplyForm> createState() => _SupplyFormState();
}

enum _SupplyStep { type, details }

class _SupplyFormState extends State<SupplyForm> {
  late _SupplyStep _step;
  late String _type;

  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _barcode = TextEditingController(
    text: widget.existing?.barcode ?? '',
  );
  late final TextEditingController _months = TextEditingController(
    text: widget.existing?.shelfLifeMonths?.toString() ?? '',
  );
  late final TextEditingController _packageSize = TextEditingController(
    text: widget.existing?.packageSize == null
        ? ''
        : fmtNum(widget.existing!.packageSize!),
  );

  final FocusNode _nameFocus = FocusNode();

  late DateTime _purchase;
  late DateTime _expiry;
  late bool _opened;
  late DateTime _openedAt;
  late bool _remind;
  late String _packageUnit;

  Supply? _barcodeMatch;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final now = DateTime.now();
    _type = e?.supplyType ?? '';
    _purchase = e?.purchaseDate ?? now;
    _expiry = e?.expiryDate ?? DateTime(now.year + 1, now.month, now.day);
    _opened = e?.openedAt != null;
    _openedAt = e?.openedAt ?? now;
    _remind = e?.remind ?? true;
    _packageUnit = e?.packageUnit ?? 'g';

    _step = _type.isEmpty ? _SupplyStep.type : _SupplyStep.details;
    if (_step == _SupplyStep.details) {
      _enterDetails();
    } else {
      widget.wizard.expectKeyboard(false);
    }

    _barcode.addListener(_onBarcodeChanged);
  }

  void _onBarcodeChanged() => _lookupBarcode(_barcode.text);

  @override
  void dispose() {
    _name.dispose();
    _barcode.dispose();
    _months.dispose();
    _packageSize.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Сканер камеры: распознанный код подставляется в поле
  /// (срабатывает и подсказка по совпадению с прошлой покупкой).
  Future<void> _scanBarcode() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
    if (!mounted || code == null || code.isEmpty) return;
    _barcode.text = code;
  }

  void _enterDetails() {
    widget.wizard.expectKeyboard(true);
    if (_name.text.trim().isEmpty) {
      requestFocusLater(context, _nameFocus);
    }
  }

  void _goToTypeStep() {
    widget.wizard.expectKeyboard(false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = _SupplyStep.type);
  }

  void _selectType(String type) {
    setState(() {
      _type = type;
      _step = _SupplyStep.details;
    });
    _enterDetails();
  }

  /// Совпал штрихкод с прошлой покупкой — предлагаем подставить
  /// бренд/название/тип (даты остаются новыми).
  Future<void> _lookupBarcode(String code) async {
    final trimmed = code.trim();
    if (trimmed.length < 4) {
      if (_barcodeMatch != null) setState(() => _barcodeMatch = null);
      return;
    }
    final match = await widget.db.findSupplyByBarcode(trimmed);
    if (!mounted) return;
    setState(() {
      _barcodeMatch =
          (match != null && match.id != widget.existing?.id) ? match : null;
    });
  }

  void _applyBarcodeMatch() {
    final m = _barcodeMatch;
    if (m == null) return;
    setState(() {
      _name.text = m.name;
      if (Catalog.supplyTypes.contains(m.supplyType)) {
        _type = m.supplyType;
      }
      _barcodeMatch = null;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _type.isEmpty) return;

    final months = int.tryParse(_months.text.trim());
    await widget.db.saveSupply(
      id: widget.existing?.id,
      name: name,
      supplyType: _type,
      purchaseDate: _purchase,
      expiryDate: _expiry,
      openedAt: _opened ? _openedAt : null,
      shelfLifeMonths: _opened ? months : null,
      packageSize: parseDouble(_packageSize.text),
      packageUnit: _packageUnit,
      barcode: _barcode.text.trim(),
      remind: _remind,
    );

    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (_step == _SupplyStep.type) {
      return WizardTypeStep(
        title: 'Выберите тип',
        options: [
          for (final type in Catalog.supplyTypes)
            WizardTypeOption(
              id: type,
              label: type,
              leading: Icon(
                Catalog.supplyIcon(type),
                color: colorScheme.primary,
                size: 24,
              ),
              plainText: true,
            ),
        ],
        onSelect: (option) => _selectType(option.id),
      );
    }

    final months = int.tryParse(_months.text.trim());
    final effective = effectiveExpiry(
      _expiry,
      _opened ? _openedAt : null,
      _opened ? months : null,
    );
    final openingShortens = _opened &&
        months != null &&
        months > 0 &&
        addMonths(_openedAt, months).isBefore(_expiry);
    final fmt = DateFormat('dd.MM.yyyy');

    return SingleChildScrollView(
      child: FormBody(
        children: [
          // Тип + карандаш, компактная строка.
          Row(
            children: [
              Expanded(
                child: Text(
                  _type,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                onPressed: _goToTypeStep,
                tooltip: 'Изменить тип',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.edit, color: colorScheme.primary),
              ),
            ],
          ),
          LabeledTextField(
            controller: _name,
            focusNode: _nameFocus,
            label: 'Бренд: Название',
            helperText: 'Например: Tetra: Хлопья для золотых рыбок',
          ),
          // Ёмкость упаковки: число + единица (г/мл).
          Row(
            children: [
              Expanded(
                child: NumberFormField(
                  controller: _packageSize,
                  label: 'Ёмкость упаковки',
                  decimal: true,
                  labelFontSize: 11,
                ),
              ),
              const SizedBox(width: 8),
              // Без галочки выбранного сегмента: иначе ширина кнопок
              // меняется при переключении и поле ёмкости «гуляет».
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'ml', label: Text('мл')),
                  ButtonSegment(value: 'g', label: Text('г')),
                ],
                selected: {_packageUnit},
                onSelectionChanged: (s) =>
                    setState(() => _packageUnit = s.first),
                style: SegmentedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          // Даты — в одной строке, без иконок календаря:
          // так обе помещаются целиком.
          Row(
            children: [
              Expanded(
                child: FormDateTimeField(
                  label: 'Покупка',
                  value: _purchase,
                  showIcon: false,
                  onChanged: (d) => setState(() => _purchase = d),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FormDateTimeField(
                  label: 'Годен до',
                  value: _expiry,
                  showIcon: false,
                  onChanged: (d) => setState(() => _expiry = d),
                ),
              ),
            ],
          ),
          // Срок после вскрытия: эффективный срок = минимум из двух.
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Упаковка вскрыта'),
            value: _opened,
            onChanged: (v) => setState(() => _opened = v),
          ),
          if (_opened) ...[
            Row(
              children: [
                Expanded(
                  child: FormDateTimeField(
                    label: 'Вскрыто',
                    value: _openedAt,
                    onChanged: (d) => setState(() => _openedAt = d),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NumberFormField(
                    controller: _months,
                    label: 'Годен после вскрытия, мес',
                    decimal: false,
                    labelFontSize: 11,
                  ),
                ),
              ],
            ),
            if (openingShortens)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Фактический срок: ${fmt.format(effective)} (после вскрытия)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.secondary,
                  ),
                ),
              ),
          ],
          // ШК — под датами; сохранение — в этой же строке.
          Row(
            children: [
              Expanded(
                child: LabeledTextField(
                  controller: _barcode,
                  label: 'Штрихкод (необязательно)',
                  keyboardType: TextInputType.number,
                  capitalize: false,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  helperText:
                      'При совпадении с прошлой покупкой подскажем название',
                  suffixIcon: IconButton(
                    onPressed: _scanBarcode,
                    tooltip: 'Сканировать штрихкод',
                    icon: Icon(
                      Icons.qr_code_scanner,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: _save,
                tooltip: 'Сохранить',
                icon: Icon(Icons.save, color: colorScheme.primary),
              ),
            ],
          ),
          if (_barcodeMatch != null)
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.auto_fix_high, size: 16),
                label: Text(
                  'Заполнить как «${_barcodeMatch!.name}»',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: _applyBarcodeMatch,
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Уведомления о сроках годности'),
            subtitle: const Text('месяц / неделя / день истечения'),
            value: _remind,
            onChanged: (v) => setState(() => _remind = v),
          ),
        ],
      ),
    );
  }
}
