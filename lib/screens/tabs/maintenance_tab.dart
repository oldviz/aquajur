import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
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
      stream: widget.db.watchMaintenance(widget.aquariumId),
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
                color: AppColors.accent,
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