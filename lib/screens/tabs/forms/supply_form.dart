// lib/screens/tabs/forms/supply_form.dart
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/catalog.dart';
import '../../../database/app_database.dart';
import '../../../services/reminder_engine.dart';
import '../../../widgets/form_helpers.dart';
import '../../../widgets/type_picker.dart';
import '../../../widgets/wizard_form_sheet.dart';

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

  final FocusNode _nameFocus = FocusNode();

  late DateTime _purchase;
  late DateTime _expiry;
  late bool _opened;
  late DateTime _openedAt;
  late bool _remind;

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
    _nameFocus.dispose();
    super.dispose();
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
          // Тип + карандаш (контракт раскладки форм).
          Row(
            children: [
              Expanded(
                child: Text(
                  _type,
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
          // Даты + сохранение (контракт: сохранение в строке с датой).
          Row(
            children: [
              Expanded(
                child: FormDateTimeField(
                  label: 'Покупка',
                  value: _purchase,
                  onChanged: (d) => setState(() => _purchase = d),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FormDateTimeField(
                  label: 'Годен до',
                  value: _expiry,
                  onChanged: (d) => setState(() => _expiry = d),
                ),
              ),
              IconButton(
                onPressed: _save,
                tooltip: 'Сохранить',
                icon: Icon(Icons.save, color: colorScheme.primary),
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
          LabeledTextField(
            controller: _barcode,
            label: 'Штрихкод (необязательно)',
            keyboardType: TextInputType.number,
            capitalize: false,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            helperText: 'При совпадении с прошлой покупкой подскажем название',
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
            title: const Text('Напоминать об истечении срока'),
            subtitle: const Text('За месяц, за неделю и в день истечения'),
            value: _remind,
            onChanged: (v) => setState(() => _remind = v),
          ),
        ],
      ),
    );
  }
}
