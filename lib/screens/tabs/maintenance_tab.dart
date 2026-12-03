import 'package:material_ui/material_ui.dart';
import '../../core/catalog.dart';
import '../../database/app_database.dart';
import '../../widgets/compact_event_tile.dart';
import '../../widgets/event_tab_view.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/maintenance_form.dart';

/// Функция открытия формы обслуживания, возвращающая дату
Future<DateTime?> showMaintenanceForm(
  BuildContext ctx,
  AppDatabase db,
  String aquariumId, {
  MaintenanceRecord? existing,
}) async {
  final result = await showWizardFormSheet<DateTime?>(
    ctx,
    (context, wizard) => MaintenanceForm(
      db: db,
      aquariumId: aquariumId,
      existing: existing,
      wizard: wizard,
    ),
    centerDetails: true,
  );
  return result;
}

class MaintenanceTab extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;

  const MaintenanceTab({super.key, required this.db, required this.aquariumId, required this.showAll, required this.onShowAllChanged});

  @override
  State<MaintenanceTab> createState() => MaintenanceTabState(); // <--- ПУБЛИЧНЫЙ КЛАСС
}

class MaintenanceTabState extends State<MaintenanceTab> { // <--- ПУБЛИЧНЫЙ КЛАСС
  DateTime? _forcedDate;
  late Stream<List<MaintenanceRecord>> _itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = widget.db.watchMaintenance(widget.aquariumId);
  }

  @override
  void didUpdateWidget(covariant MaintenanceTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aquariumId != widget.aquariumId) {
      _itemsStream = widget.db.watchMaintenance(widget.aquariumId);
    }
  }

  // Метод для внешнего управления датой
  void navigateToDate(DateTime date) {
    setState(() {
      _forcedDate = date;
    });
  }

  Future<void> _handleOpenForm({MaintenanceRecord? existing}) async {
    final newDate = await showMaintenanceForm(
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

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MaintenanceRecord>>(
      stream: _itemsStream,
      builder: (_, snapshot) {
        final items = snapshot.data ?? [];

        return EventTabView<MaintenanceRecord>(
          items: items,
          emptyMessage: 'Записей обслуживания нет',
          showAll: widget.showAll,
          onShowAllChanged: widget.onShowAllChanged,
          getDate: (item) => item.actionDate,
          getItemLabel: (item) => item.maintenanceType,
          forcedDate: _forcedDate, // <--- ПЕРЕДАЕМ КОМАНДУ
          itemBuilder: (ctx, item) {
            final showAmount = Catalog.isWaterChange(item.maintenanceType);
            return CompactEventTile(
              leading: Icon(
                Catalog.maintenanceIcon(item.maintenanceType),
                color: Theme.of(ctx).colorScheme.primary,
              ),
              title: item.maintenanceType,
              value: showAmount ? '${item.volumeOrAmount} л' : '',
              onEdit: () => _handleOpenForm(existing: item),
              onDelete: () => widget.db.softDeleteMaintenance(item.id),
            );
          },
        );
      },
    );
  }
}