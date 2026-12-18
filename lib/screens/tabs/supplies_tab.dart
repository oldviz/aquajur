// lib/screens/tabs/supplies_tab.dart
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/catalog.dart';
import '../../database/app_database.dart';
import '../../services/reminder_engine.dart';
import '../../services/supply_filter_service.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/supply_form.dart';

/// Вкладка «Запасы»: корма, тесты, лекарства… со сроками годности.
/// Глобальная (общая для всех аквариумов), живёт на экране «База знаний».
class SuppliesTab extends StatefulWidget {
  final AppDatabase db;

  const SuppliesTab({super.key, required this.db});

  @override
  State<SuppliesTab> createState() => _SuppliesTabState();
}

class _SuppliesTabState extends State<SuppliesTab> {
  bool _showArchived = false;
  late Stream<List<Supply>> _stream;

  static final _fmt = DateFormat('dd.MM.yyyy');

  @override
  void initState() {
    super.initState();
    _stream = widget.db.watchSupplies(archived: _showArchived);
  }

  void _toggleArchived() {
    setState(() {
      _showArchived = !_showArchived;
      _stream = widget.db.watchSupplies(archived: _showArchived);
    });
  }

  DateTime _effective(Supply s) =>
      effectiveExpiry(s.expiryDate, s.openedAt, s.shelfLifeMonths);

  int _daysLeft(Supply s) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final e = _effective(s);
    return DateTime(e.year, e.month, e.day).difference(today).inDays;
  }

  Color _expiryColor(int daysLeft) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (daysLeft <= 0) {
      return dark ? AppColors.negativeDark : AppColors.negativeLight;
    }
    if (daysLeft <= 7) return Colors.orange;
    if (daysLeft <= 30) return Colors.amber.shade700;
    return dark ? AppColors.positiveDark : AppColors.positiveLight;
  }

  String _expiryText(Supply s) {
    final days = _daysLeft(s);
    final e = _effective(s);
    final openingShortens = s.openedAt != null &&
        s.shelfLifeMonths != null &&
        s.shelfLifeMonths! > 0 &&
        addMonths(s.openedAt!, s.shelfLifeMonths!).isBefore(s.expiryDate);
    final suffix = openingShortens ? ' · после вскрытия' : '';
    if (days < 0) return 'Истёк ${-days} дн назад$suffix';
    if (days == 0) return 'Истекает сегодня$suffix';
    return 'Годен до ${_fmt.format(e)} · $days дн$suffix';
  }

  Future<void> _openForm({Supply? existing}) async {
    await showWizardFormSheet<bool>(
      context,
      (ctx, wizard) => SupplyForm(
        db: widget.db,
        existing: existing,
        wizard: wizard,
      ),
      centerDetails: true,
    );
  }

  Future<void> _archive(Supply s) async {
    await widget.db.setSupplyArchived(s.id, !s.archived);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s.archived ? 'Возвращено из архива' : 'Запись в архиве'),
      action: SnackBarAction(
        label: 'Отмена',
        onPressed: () => widget.db.setSupplyArchived(s.id, s.archived),
      ),
    ));
  }

  Future<void> _delete(Supply s) async {
    await widget.db.softDeleteSupply(s.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('«${s.name}» удалено'),
      action: SnackBarAction(
        label: 'Отмена',
        onPressed: () => widget.db.restoreSupply(s.id),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filter = context.watch<SupplyFilterService>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final type in Catalog.supplyTypes)
                FilterChip(
                  label: Text(type),
                  labelStyle: const TextStyle(fontSize: 12),
                  visualDensity: VisualDensity.compact,
                  selected: filter.isEnabled(type),
                  onSelected: (_) => filter.toggle(type),
                ),
              ChoiceChip(
                label: const Text('Архив'),
                labelStyle: const TextStyle(fontSize: 12),
                visualDensity: VisualDensity.compact,
                selected: _showArchived,
                onSelected: (_) => _toggleArchived(),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Supply>>(
            stream: _stream,
            builder: (_, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = (snapshot.data ?? [])
                  .where((s) => filter.isEnabled(s.supplyType))
                  .toList()
                ..sort((a, b) => _effective(a).compareTo(_effective(b)));

              if (items.isEmpty) {
                return Center(
                  child: Text(
                    _showArchived ? 'В архиве пусто' : 'Запасов пока нет',
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 90),
                itemCount: items.length,
                itemBuilder: (_, index) {
                  final s = items[index];
                  final days = _daysLeft(s);
                  final color = _expiryColor(days);
                  final parts = Catalog.splitTypeLabel(s.name);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      onTap: () => _openForm(existing: s),
                      leading: Icon(
                        Catalog.supplyIcon(s.supplyType),
                        color: color,
                        size: 28,
                      ),
                      title: Row(
                        children: [
                          if (parts.code.isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                parts.code,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: cs.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              parts.name.isEmpty ? parts.code : parts.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            _expiryText(s),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                          Text(
                            '${s.supplyType} · куплено ${_fmt.format(s.purchaseDate)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!s.remind)
                            Icon(
                              Icons.notifications_off_outlined,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                          PopupMenuButton<String>(
                            tooltip: 'Действия',
                            onSelected: (action) {
                              switch (action) {
                                case 'edit':
                                  _openForm(existing: s);
                                case 'archive':
                                  _archive(s);
                                case 'delete':
                                  _delete(s);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Редактировать'),
                              ),
                              PopupMenuItem(
                                value: 'archive',
                                child: Text(s.archived
                                    ? 'Вернуть из архива'
                                    : 'В архив'),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Удалить'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
