// lib/screens/tabs/encyclopedia_tab.dart
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/catalog.dart';
import '../../services/encyclopedia_service.dart';
import '../../widgets/hydrobiont_icons/hydrobiont_glyph.dart';
import '../encyclopedia_species_screen.dart';
import 'hydrobionts_tab.dart' show hydrobiontTypeColor;

/// Вкладка «Справочник»: энциклопедия видов из JSON-файлов
/// (assets/encyclopedia). Список общий для всех аквариумов,
/// без даты и переключателя «Показать всё».
class EncyclopediaTab extends StatefulWidget {
  const EncyclopediaTab({super.key});

  @override
  State<EncyclopediaTab> createState() => _EncyclopediaTabState();
}

class _EncyclopediaTabState extends State<EncyclopediaTab> {
  @override
  void initState() {
    super.initState();
    context.read<EncyclopediaService>().load();
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<EncyclopediaService>();
    final filter = context.watch<EncyclopediaFilterService>();
    final cs = Theme.of(context).colorScheme;

    final all = service.species;
    final totals = <String, int>{};
    for (final s in all) {
      totals[s.type] = (totals[s.type] ?? 0) + 1;
    }
    final visible = all.where((s) => filter.isEnabled(s.type)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Видов: ${visible.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        _filterBar(context, filter, totals),
        Expanded(
          child: _body(context, filter, visible, all.isEmpty),
        ),
      ],
    );
  }

  Widget _filterBar(
    BuildContext ctx,
    EncyclopediaFilterService filter,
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

  Widget _body(
    BuildContext ctx,
    EncyclopediaFilterService filter,
    List<EncyclopediaSpecies> visible,
    bool isEmpty,
  ) {
    final cs = Theme.of(ctx).colorScheme;

    if (isEmpty) {
      return _emptyState(
        ctx,
        icon: Icons.menu_book_outlined,
        title: 'Справочник пока пуст',
        hint: 'Добавьте JSON-файлы видов в assets/encyclopedia '
            'и пересоберите приложение.',
      );
    }

    if (visible.isEmpty) {
      return _emptyState(
        ctx,
        icon: Icons.visibility_off_outlined,
        title: filter.noneEnabled
            ? 'Все типы скрыты'
            : 'Нет видов выбранных типов',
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
          final s = visible[i];
          return _SpeciesTile(
            species: s,
            onTap: () => Navigator.push(
              c,
              MaterialPageRoute(
                builder: (_) => EncyclopediaSpeciesScreen(species: s),
              ),
            ),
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

/// Кнопка-фильтр: пиктограмма типа + число видов.
/// Поведение и вид — как во вкладке «Обитатели».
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
                              color: active ? color : cs.onSurfaceVariant,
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

/// Строка списка: пиктограмма и название (без количества и стрелки).
class _SpeciesTile extends StatelessWidget {
  final EncyclopediaSpecies species;
  final VoidCallback onTap;

  const _SpeciesTile({required this.species, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = hydrobiontTypeColor(species.type, cs);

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
                  type: species.type,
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
                    species.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Латинское название под русским; тип показывает
                  // пиктограмма. Строка зарезервирована и без латыни,
                  // чтобы список был ровным.
                  SizedBox(
                    height: 14,
                    child: Text(
                      species.latin ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}