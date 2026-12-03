// lib/screens/tabs/fertilizers_tab.dart
import 'package:material_ui/material_ui.dart';
import '../../core/catalog.dart';
import '../../database/app_database.dart';
import '../../widgets/compact_event_tile.dart';
import '../../widgets/event_tab_view.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/fertilizer_form.dart';

Future<DateTime?> showFertilizerForm(
  BuildContext ctx,
  AppDatabase db,
  String aquariumId, {
  FertilizerApplication? existing,
}) async {
  final aquarium = await (db.select(db.aquariums)..where((t) => t.id.equals(aquariumId))).getSingle();
  if (!ctx.mounted) return null;

  final result = await showWizardFormSheet<DateTime?>(
    ctx,
    (context, wizard) => FertilizerForm(
      db: db,
      aquariumId: aquariumId,
      aquariumVolume: aquarium.volume,
      existing: existing,
      wizard: wizard,
    ),
    centerDetails: true,
  );
  return result;
}

class FertilizersTab extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;

  const FertilizersTab({super.key, required this.db, required this.aquariumId, required this.showAll, required this.onShowAllChanged});

  @override
  State<FertilizersTab> createState() => FertilizersTabState(); // ПУБЛИЧНОЕ ИМЯ
}

// ПУБЛИЧНЫЙ КЛАСС STATE
class FertilizersTabState extends State<FertilizersTab> {
  DateTime? _forcedDate;
  late Stream<List<FertilizerApplicationWithTypeName>> _itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = widget.db.watchFertilizers(widget.aquariumId);
  }

  @override
  void didUpdateWidget(covariant FertilizersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aquariumId != widget.aquariumId) {
      _itemsStream = widget.db.watchFertilizers(widget.aquariumId);
    }
  }

  // МЕТОД ДЛЯ ВЫЗОВА ИЗ РОДИТЕЛЯ
  void navigateToDate(DateTime date) {
    setState(() {
      _forcedDate = date;
    });
  }

  Future<void> _handleOpenForm({FertilizerApplication? existing}) async {
    final newDate = await showFertilizerForm(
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
    return StreamBuilder<List<FertilizerApplicationWithTypeName>>(
      stream: _itemsStream,
      builder: (_, snapshot) {
        final items = snapshot.data ?? [];

        return EventTabView<FertilizerApplicationWithTypeName>(
          items: items,
          emptyMessage: 'Удобрений пока нет',
          showAll: widget.showAll,
          onShowAllChanged: widget.onShowAllChanged,
          getDate: (item) => item.application.actionDate,
          getItemLabel: (item) => item.typeName,
          forcedDate: _forcedDate,
          itemBuilder: (ctx, item) {
            final parts = Catalog.splitTypeLabel(item.typeName);
            final value = '${item.application.dosage.toStringAsFixed(2)} мг/л\n(${item.application.totalAmount.toStringAsFixed(1)} всего)';

            return CompactEventTile(
              leading: EventCodeLabel(text: parts.code),
              title: parts.name.isEmpty ? parts.code : parts.name,
              value: value,
              valueStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
              onEdit: () => _handleOpenForm(existing: item.application),
              onDelete: () => widget.db.softDeleteFertilizer(item.application.id),
            );
          },
        );
      },
    );
  }
}