// lib/screens/tabs/hydrobionts_tab.dart
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/catalog.dart';
import '../../core/hydrobiont_reasons.dart';
import '../../database/app_database.dart';
import '../../services/hydrobiont_filter_service.dart';
import '../../widgets/compact_event_tile.dart';
import '../../widgets/event_tab_view.dart';
import '../../widgets/hydrobiont_icons/hydrobiont_glyph.dart';
import '../../widgets/hydrobiont_icons/hydrobiont_reason_glyph.dart';
import '../../widgets/stable_form_sheet.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/hydrobiont_form.dart';

/// Цвет типа обитателя. Палитра привязана к смыслу и держится в одном
/// тоне насыщенности: рыбы — вода, растения — зелень,
/// ракообразные — янтарь, моллюски — фиолет.
Color hydrobiontTypeColor(String type, ColorScheme cs) {
  final dark = cs.brightness == Brightness.dark;
  if (type.contains('Рыб')) return cs.primary;
  if (type.contains('Растен')) {
    return dark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32);
  }
  if (type.contains('Ракообраз') ||
      type.contains('Креветк') ||
      type.contains('Краб')) {
    return dark ? const Color(0xFFFFB74D) : const Color(0xFFE65100);
  }
  if (type.contains('Моллюск') || type.contains('Улитк')) {
    return dark ? const Color(0xFFCE93D8) : const Color(0xFF6A1B9A);
  }
  return cs.secondary;
}

int _typeOrder(String type) {
  final i = Catalog.hydrobiontTypes.indexOf(type);
  return i < 0 ? 99 : i;
}

String _speciesKey(String type, String species) =>
    '$type|${species.trim().toLowerCase()}';

/// Функция открытия формы обитателя, возвращающая дату
Future<DateTime?> showHydrobiontForm(
  BuildContext ctx,
  AppDatabase db,
  String aquariumId, {
  Hydrobiont? existing,
  String? presetType,
  String? presetSpecies,
  String? presetAction,
}) async {
  final result = await showWizardFormSheet<DateTime?>(
    ctx,
    (context, wizard) => HydrobiontForm(
      db: db,
      aquariumId: aquariumId,
      existing: existing,
      presetType: presetType,
      presetSpecies: presetSpecies,
      presetAction: presetAction,
      wizard: wizard,
    ),
    centerDetails: true,
  );
  return result;
}

/// Одна строка сводки: вид обитателя и его текущее количество.
class _Population {
  final String type;
  final String species;
  final int quantity;
  final DateTime lastChange;
  final List<Hydrobiont> records;

  const _Population({
    required this.type,
    required this.species,
    required this.quantity,
    required this.lastChange,
    required this.records,
  });
}

class _PopulationAccum {
  final String type;
  String display;
  int net = 0;
  DateTime last;
  final List<Hydrobiont> records = [];

  _PopulationAccum({
    required this.type,
    required this.display,
    required this.last,
  });
}

class HydrobiontsTab extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;

  const HydrobiontsTab({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.showAll,
    required this.onShowAllChanged,
  });

  @override
  State<HydrobiontsTab> createState() => HydrobiontsTabState();
}

class HydrobiontsTabState extends State<HydrobiontsTab> {
  DateTime? _forcedDate;
  late Stream<List<Hydrobiont>> _itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = widget.db.watchHydrobionts(widget.aquariumId);
  }

  @override
  void didUpdateWidget(covariant HydrobiontsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aquariumId != widget.aquariumId) {
      _itemsStream = widget.db.watchHydrobionts(widget.aquariumId);
    }
  }

  /// Метод для внешнего управления датой (используется в режиме журнала).
  void navigateToDate(DateTime date) {
    setState(() {
      _forcedDate = date;
    });
  }

  Future<void> _handleOpenForm({Hydrobiont? existing}) async {
    final newDate = await showHydrobiontForm(
      context,
      widget.db,
      widget.aquariumId,
      existing: existing,
    );
    if (newDate != null && mounted) {
      setState(() {
        _forcedDate = newDate;
      });
    }
  }

  /// Считает текущее население: посадки минус изъятия по каждому виду.
  List<_Population> _buildPopulation(List<Hydrobiont> items) {
    final sorted = [...items]
      ..sort((a, b) => a.actionDate.compareTo(b.actionDate));
    final acc = <String, _PopulationAccum>{};

    for (final h in sorted) {
      final name = h.species.trim();
      if (name.isEmpty) continue;
      final key = _speciesKey(h.hydrobiontType, name);
      final a = acc.putIfAbsent(
        key,
        () => _PopulationAccum(
          type: h.hydrobiontType,
          display: name,
          last: h.actionDate,
        ),
      );
      a.net += h.action == 'removed' ? -h.quantity : h.quantity;
      a.display = name; // актуальное написание — из последней записи
      a.last = h.actionDate;
      a.records.add(h);
    }

    final result = <_Population>[];
    for (final a in acc.values) {
      if (a.net <= 0) continue;
      result.add(_Population(
        type: a.type,
        species: a.display,
        quantity: a.net,
        lastChange: a.last,
        records: a.records,
      ));
    }

    result.sort((a, b) {
      final t = _typeOrder(a.type).compareTo(_typeOrder(b.type));
      if (t != 0) return t;
      return a.species.toLowerCase().compareTo(b.species.toLowerCase());
    });
    return result;
  }

  Future<void> _openSpecies(_Population p) async {
    await showStableFormSheet(
      context,
      _SpeciesSheet(
        db: widget.db,
        aquariumId: widget.aquariumId,
        type: p.type,
        species: p.species,
      ),
      initialKeyboardHint: 0,
      rememberKeyboardHeight: false,
    );
  }

  Future<void> _deleteWithUndo(Hydrobiont h) async {
    await widget.db.softDeleteHydrobiont(h.id);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Запись «${h.species}» удалена'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () {
            widget.db.saveHydrobiont(
              widget.aquariumId,
              h.id,
              h.species,
              h.quantity,
              h.action,
              h.hydrobiontType,
              h.actionDate,
              reason: h.reason,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = context.watch<HydrobiontFilterService>();

    return StreamBuilder<List<Hydrobiont>>(
      stream: _itemsStream,
      builder: (ctx, snapshot) {
        final items = snapshot.data ?? [];

        // === РЕЖИМ ЖУРНАЛА (переключатель включён) ===
        if (widget.showAll) {
          return EventTabView<Hydrobiont>(
            items: items,
            emptyMessage: 'Записей пока нет',
            showAll: true,
            onShowAllChanged: widget.onShowAllChanged,
            getDate: (item) => item.actionDate,
            getItemLabel: (item) => item.hydrobiontType,
            forcedDate: _forcedDate,
            itemBuilder: (c, item) {
              final added = item.action == 'added';
              final dark = Theme.of(c).brightness == Brightness.dark;
              final color = added
                  ? (dark ? AppColors.positiveDark : AppColors.positiveLight)
                  : (dark ? AppColors.negativeDark : AppColors.negativeLight);
              final reason = normalizeReason(item.reason, item.action);
              return CompactEventTile(
                leading: HydrobiontGlyph(
                  type: item.hydrobiontType,
                  color: color,
                  size: 28,
                ),
                title: item.species,
                // В слоте значения — пиктограмма причины и количество.
                valueWidget: Tooltip(
                  message: reasonByCode(reason, item.action).label,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HydrobiontReasonGlyph(
                        reason: reason,
                        color: color,
                        size: 18,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${item.quantity}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                onEdit: () => _handleOpenForm(existing: item),
                onDelete: () => _deleteWithUndo(item),
              );
            },
          );
        }

        // === РЕЖИМ СВОДКИ (переключатель выключен) ===
        final population = _buildPopulation(items);
        final totals = <String, int>{};
        for (final p in population) {
          totals[p.type] = (totals[p.type] ?? 0) + p.quantity;
        }
        final visible =
            population.where((p) => filter.isEnabled(p.type)).toList();
        final visibleTotal =
            visible.fold<int>(0, (sum, p) => sum + p.quantity);

        return Column(
          children: [
            _summaryHeader(ctx, visible.length, visibleTotal),
            _filterBar(ctx, filter, totals),
            Expanded(
              child: _summaryBody(
                ctx,
                filter: filter,
                visible: visible,
                hasAnyRecords: items.isNotEmpty,
                hasPopulation: population.isNotEmpty,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _summaryHeader(BuildContext ctx, int speciesCount, int totalCount) {
    final cs = Theme.of(ctx).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Видов: $speciesCount • Всего: $totalCount',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(
            width: 135,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Показать всё',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ),
                Switch(
                  value: widget.showAll,
                  onChanged: widget.onShowAllChanged,
                  activeThumbColor: cs.primary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Четыре фильтра в одну строку: только пиктограмма и количество.
  /// Название типа доступно по долгому нажатию (подсказка) и в списке ниже.
  Widget _filterBar(
    BuildContext ctx,
    HydrobiontFilterService filter,
    Map<String, int> totals,
  ) {
    const gap = 8.0;
    final types = Catalog.hydrobiontTypes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(
        children: [
          for (var i = 0; i < types.length; i++) ...[
            if (i > 0) const SizedBox(width: gap),
            Expanded(
              child: _FilterChip(
                type: types[i],
                active: filter.isEnabled(types[i]),
                count: totals[types[i]] ?? 0,
                onTap: () => filter.toggle(types[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryBody(
    BuildContext ctx, {
    required HydrobiontFilterService filter,
    required List<_Population> visible,
    required bool hasAnyRecords,
    required bool hasPopulation,
  }) {
    final cs = Theme.of(ctx).colorScheme;

    if (!hasAnyRecords) {
      return _emptyState(
        ctx,
        icon: Icons.waves,
        title: 'В аквариуме пока никого нет',
        hint: 'Нажмите «+», чтобы добавить первого обитателя.',
      );
    }

    if (!hasPopulation) {
      return _emptyState(
        ctx,
        icon: Icons.inbox_outlined,
        title: 'Все обитатели изъяты',
        hint: 'Записи об изъятии есть в журнале — '
            'включите «Показать всё», чтобы посмотреть историю.',
      );
    }

    if (visible.isEmpty) {
      return _emptyState(
        ctx,
        icon: Icons.visibility_off_outlined,
        title: filter.noneEnabled
            ? 'Все типы скрыты'
            : 'Нет обитателей выбранных типов',
        hint: 'Включите нужные кнопки выше или покажите все типы.',
        action: TextButton.icon(
          onPressed: filter.enableAll,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Показать все типы'),
          style: TextButton.styleFrom(foregroundColor: cs.primary),
        ),
      );
    }

    return RawScrollbar(
      thumbVisibility: true,
      interactive: true,
      thickness: 4,
      radius: const Radius.circular(2),
      thumbColor: cs.primary.withValues(alpha: 0.45),
      trackColor: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 2, bottom: 90, right: 6),
        itemCount: visible.length,
        itemBuilder: (c, i) {
          final p = visible[i];
          return _PopulationTile(
            population: p,
            onTap: () => _openSpecies(p),
          );
        },
      ),
    );
  }

  Widget _emptyState(
    BuildContext ctx, {
    required IconData icon,
    required String title,
    required String hint,
    Widget? action,
  }) {
    final cs = Theme.of(ctx).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: cs.outline),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            if (action != null) ...[
              const SizedBox(height: 8),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

/// Кнопка-фильтр: пиктограмма типа + счётчик текущего количества.
/// Активная — цветная подсветка, рамка и мягкое свечение;
/// выключенная — приглушённая поверхность и серая пиктограмма.
class _FilterChip extends StatelessWidget {
  final String type;
  final bool active;
  final int count;
  final VoidCallback onTap;

  const _FilterChip({
    required this.type,
    required this.active,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = hydrobiontTypeColor(type, cs);
    final radius = BorderRadius.circular(12);

    return Semantics(
      button: true,
      selected: active,
      label: type,
      child: Tooltip(
        message: active ? '$type — показано' : '$type — скрыто',
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.16)
                : cs.surfaceContainerHighest.withValues(alpha: 0.40),
            borderRadius: radius,
            border: Border.all(
              color: active
                  ? color.withValues(alpha: 0.80)
                  : cs.outlineVariant,
              width: active ? 1.6 : 1,
            ),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.20),
                      blurRadius: 10,
                      spreadRadius: -2,
                    ),
                  ]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HydrobiontGlyph(
                      type: type,
                      color: active ? color : cs.outline,
                      size: 24,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: active
                                ? color.withValues(alpha: 0.22)
                                : cs.outlineVariant.withValues(alpha: 0.30),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$count',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color:
                                  active ? color : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Строка сводки: пиктограмма, название, количество.
class _PopulationTile extends StatelessWidget {
  final _Population population;
  final VoidCallback onTap;

  const _PopulationTile({required this.population, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = hydrobiontTypeColor(population.type, cs);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Center(
                child: HydrobiontGlyph(
                  type: population.type,
                  color: color,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    population.species,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    population.type,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${population.quantity}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: color,
                    height: 1.0,
                  ),
                ),
                Text(
                  'шт',
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: cs.outline),
          ],
        ),
      ),
    );
  }
}

/// Карточка вида: текущее количество, быстрые действия и вся история записей.
class _SpeciesSheet extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final String type;
  final String species;

  const _SpeciesSheet({
    required this.db,
    required this.aquariumId,
    required this.type,
    required this.species,
  });

  @override
  State<_SpeciesSheet> createState() => _SpeciesSheetState();
}

class _SpeciesSheetState extends State<_SpeciesSheet> {
  AppDatabase get db => widget.db;
  String get aquariumId => widget.aquariumId;
  String get type => widget.type;
  String get species => widget.species;

  late final Stream<List<Hydrobiont>> _recordsStream;

  @override
  void initState() {
    super.initState();
    _recordsStream = db.watchHydrobionts(aquariumId);
  }

  String _fmt(DateTime d) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}.${d.year} ${p(d.hour)}:${p(d.minute)}';
  }

  Future<void> _openForm(
    BuildContext ctx, {
    Hydrobiont? existing,
    String? action,
  }) async {
    await showHydrobiontForm(
      ctx,
      db,
      aquariumId,
      existing: existing,
      presetType: type,
      presetSpecies: species,
      presetAction: action,
    );
  }

  Future<void> _delete(BuildContext ctx, Hydrobiont h) async {
    await db.softDeleteHydrobiont(h.id);
    if (!ctx.mounted) return;
    final messenger = ScaffoldMessenger.of(ctx);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Запись от ${_fmt(h.actionDate)} удалена'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () {
            db.saveHydrobiont(
              aquariumId,
              h.id,
              h.species,
              h.quantity,
              h.action,
              h.hydrobiontType,
              h.actionDate,
              reason: h.reason,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = hydrobiontTypeColor(type, cs);
    final dark = cs.brightness == Brightness.dark;
    final positive =
        dark ? AppColors.positiveDark : AppColors.positiveLight;
    final negative =
        dark ? AppColors.negativeDark : AppColors.negativeLight;
    final key = _speciesKey(type, species);

    return StreamBuilder<List<Hydrobiont>>(
      stream: _recordsStream,
      builder: (ctx, snapshot) {
        final records = (snapshot.data ?? [])
            .where((h) => _speciesKey(h.hydrobiontType, h.species) == key)
            .toList()
          ..sort((a, b) => b.actionDate.compareTo(a.actionDate));

        var net = 0;
        for (final h in records) {
          net += h.action == 'removed' ? -h.quantity : h.quantity;
        }
        final current = net > 0 ? net : 0;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: color.withValues(alpha: 0.4)),
                  ),
                  child: Center(
                    child: HydrobiontGlyph(type: type, color: color, size: 26),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        species,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        type,
                        style: TextStyle(
                            fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Закрыть',
                  icon: Icon(Icons.close, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Сейчас в аквариуме',
                      style: TextStyle(
                          fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                  ),
                  Text(
                    '$current шт',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => _openForm(context, action: 'added'),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Добавить'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openForm(context, action: 'removed'),
                    icon: const Icon(Icons.remove, size: 18),
                    label: const Text('Убрать'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: negative,
                      side: BorderSide(
                          color: negative.withValues(alpha: 0.6)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.history, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  'История записей (${records.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Записей по этому виду нет.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              )
            else
              for (final h in records)
                CompactEventTile(
                  leading: Tooltip(
                    message: reasonByCode(
                            normalizeReason(h.reason, h.action), h.action)
                        .label,
                    child: HydrobiontReasonGlyph(
                      reason: normalizeReason(h.reason, h.action),
                      color: h.action == 'added' ? positive : negative,
                      size: 22,
                    ),
                  ),
                  title: _fmt(h.actionDate),
                  value:
                      '${h.action == 'added' ? '+' : '−'}${h.quantity}',
                  valueStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: h.action == 'added' ? positive : negative,
                  ),
                  onEdit: () => _openForm(context, existing: h),
                  onDelete: () => _delete(context, h),
                ),
          ],
        );
      },
    );
  }
}