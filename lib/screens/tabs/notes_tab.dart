// lib/screens/tabs/notes_tab.dart
import 'package:material_ui/material_ui.dart';
import '../../database/app_database.dart';
import '../../widgets/compact_event_tile.dart';
import '../../widgets/event_tab_view.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/note_form.dart';

/// Функция открытия формы заметки, возвращающая дату
Future<DateTime?> showNoteForm(
  BuildContext ctx,
  AppDatabase db,
  String aquariumId, {
  Note? existing,
}) async {
  final result = await showWizardFormSheet<DateTime?>(
    ctx,
    (context, wizard) => NoteForm(
      db: db,
      aquariumId: aquariumId,
      existing: existing,
      wizard: wizard,
    ),
    centerDetails: true,
  );
  return result;
}

class NotesTab extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;

  const NotesTab({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.showAll,
    required this.onShowAllChanged,
  });

  @override
  State<NotesTab> createState() => NotesTabState();
}

class NotesTabState extends State<NotesTab> {
  DateTime? _forcedDate;
  late Stream<List<Note>> _itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = widget.db.watchNotes(widget.aquariumId);
  }

  @override
  void didUpdateWidget(covariant NotesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aquariumId != widget.aquariumId) {
      _itemsStream = widget.db.watchNotes(widget.aquariumId);
    }
  }

  // Метод для внешнего управления датой
  void navigateToDate(DateTime date) {
    setState(() {
      _forcedDate = date;
    });
  }

  Future<void> _handleOpenForm({Note? existing}) async {
    final newDate = await showNoteForm(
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
    return StreamBuilder<List<Note>>(
      stream: _itemsStream,
      builder: (_, snapshot) {
        final items = snapshot.data ?? [];
        return EventTabView<Note>(
          items: items,
          emptyMessage: 'Заметок пока нет',
          showAll: widget.showAll,
          onShowAllChanged: widget.onShowAllChanged,
          getDate: (item) => item.noteDate,
          getItemLabel: (item) => '',
          sortByDateInDailyView: true,
          forcedDate: _forcedDate,
          itemBuilder: (ctx, item) {
            return CompactEventTile(
              title: item.content,
              // Заметка показывается целиком, в несколько строк.
              titleMaxLines: null,
              onEdit: () => _handleOpenForm(existing: item),
              onDelete: () => widget.db.softDeleteNote(item.id),
            );
          },
        );
      },
    );
  }
}