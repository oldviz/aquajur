import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../widgets/aquarium_header.dart';
import '../widgets/scroll_edge_fades.dart';
import '../widgets/wizard_form_sheet.dart'; 
import 'aquarium_form_screen.dart';
import 'settings_screen.dart';

// Импорты вкладок (для GlobalKey типов State)
import 'tabs/tests_tab.dart';
import 'tabs/fertilizers_tab.dart';
import 'tabs/maintenance_tab.dart';
import 'tabs/hydrobionts_tab.dart';
import 'tabs/notes_tab.dart';
import 'tabs/encyclopedia_tab.dart';

// Импорты форм (для создания виджетов внутри шторки)
import 'tabs/forms/test_form.dart';
import 'tabs/forms/fertilizer_form.dart';
import 'tabs/forms/maintenance_form.dart';
import 'tabs/forms/hydrobiont_form.dart';
import 'tabs/forms/note_form.dart';

class AquariumDetailScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;

  const AquariumDetailScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<AquariumDetailScreen> createState() => _AquariumDetailScreenState();
}

class _AquariumDetailScreenState extends State<AquariumDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _showAll = false;
  late Aquarium _currentAquarium;

  // === GLOBAL KEYS ДЛЯ УПРАВЛЕНИЯ ВКЛАДКАМИ (Используем ПУБЛИЧНЫЕ типы State) ===
  final GlobalKey<TestsTabState> _testsKey = GlobalKey<TestsTabState>();
  final GlobalKey<FertilizersTabState> _fertilizersKey = GlobalKey<FertilizersTabState>();
  final GlobalKey<MaintenanceTabState> _maintenanceKey = GlobalKey<MaintenanceTabState>();
  final GlobalKey<HydrobiontsTabState> _hydrobiontsKey = GlobalKey<HydrobiontsTabState>();
  final GlobalKey<NotesTabState> _notesKey = GlobalKey<NotesTabState>();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    // Перестраиваем FAB при смене вкладки (на Справочнике он скрыт).
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _currentAquarium = widget.aquarium;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _onShowAllChanged(bool v) => setState(() => _showAll = v);

  void _handleSettings() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SettingsScreen(db: widget.db)),
      );

  Future<void> _confirmDelete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить аквариум?'),
        content: const Text('Это действие нельзя отменить.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await widget.db.deleteAquarium(_currentAquarium.id);
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _handleEdit() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AquariumFormScreen(
          db: widget.db,
          aquarium: _currentAquarium,
        ),
      ),
    );

    if (result is Aquarium && mounted) {
      setState(() => _currentAquarium = result);
    }
  }

  // --- ЛОГИКА ОТКРЫТИЯ ФОРМ ЧЕРЕЗ КНОПКУ + ---

  void _handleFabPress() {
    switch (_tabController.index) {
      case 0:
        _openTestForm();
        break;
      case 1:
        _openFertilizerForm();
        break;
      case 2:
        _openMaintenanceForm();
        break;
      case 3:
        _openHydrobiontForm();
        break;
      case 4:
        _openNoteForm();
        break;
      // case 5: // Справочник — кнопка «+» отключена (см. build).
      //   break;
    }
  }

  Future<void> _openTestForm() async {
    final date = await showWizardFormSheet<DateTime?>(
      context,
      (ctx, wizard) => TestForm(
        db: widget.db,
        aquariumId: _currentAquarium.id,
        wizard: wizard,
      ),
      centerDetails: true,
    );
    
    // Если дата вернулась, переключаем вкладку Тесты на эту дату
    if (date != null) {
      _testsKey.currentState?.navigateToDate(date);
    }
  }

  Future<void> _openFertilizerForm() async {
    final date = await showWizardFormSheet<DateTime?>(
      context,
      (ctx, wizard) => FertilizerForm(
        db: widget.db,
        aquariumId: _currentAquarium.id,
        aquariumVolume: _currentAquarium.volume,
        wizard: wizard,
      ),
      centerDetails: true,
    );

    if (date != null) {
      _fertilizersKey.currentState?.navigateToDate(date);
    }
  }

  Future<void> _openMaintenanceForm() async {
    final date = await showWizardFormSheet<DateTime?>(
      context,
      (ctx, wizard) => MaintenanceForm(
        db: widget.db,
        aquariumId: _currentAquarium.id,
        wizard: wizard,
      ),
      centerDetails: true,
    );

    if (date != null) {
      _maintenanceKey.currentState?.navigateToDate(date);
    }
  }

  Future<void> _openHydrobiontForm() async {
    final date = await showWizardFormSheet<DateTime?>(
      context,
      (ctx, wizard) => HydrobiontForm(
        db: widget.db,
        aquariumId: _currentAquarium.id,
        wizard: wizard,
      ),
      centerDetails: true,
    );

    if (date != null) {
      _hydrobiontsKey.currentState?.navigateToDate(date);
    }
  }

  Future<void> _openNoteForm() async {
    final date = await showWizardFormSheet<DateTime?>(
      context,
      (ctx, wizard) => NoteForm(
        db: widget.db,
        aquariumId: _currentAquarium.id,
        wizard: wizard,
      ),
      centerDetails: true,
    );

    if (date != null) {
      _notesKey.currentState?.navigateToDate(date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      resizeToAvoidBottomInset: false, 
      
      floatingActionButtonLocation: const _StaticFabLocation(bottomMargin: 60.0, rightMargin: 60.0),

      // На вкладке «Справочник» (индекс 5) кнопка «+» скрыта:
      // записи ведутся JSON-файлами. Вариант FAB для Справочника
      // оставлен закомментированным на случай возврата кнопки.
      floatingActionButton: _tabController.index == 5
          ? null // FloatingActionButton(onPressed: _handleFabPress, child: const Icon(Icons.add)),
          : FloatingActionButton(
              onPressed: _handleFabPress,
              child: const Icon(Icons.add),
            ),
      
      body: SafeArea(
        top: true,
        bottom: true,
        child: Column(
          children: [
            AquariumHeader(
              aquarium: _currentAquarium,
              onBack: () => Navigator.pop(context),
              onEdit: _handleEdit,
              onDelete: _confirmDelete,
              onSettings: _handleSettings,
            ),
            // Вкладки прокручиваются: новые могут не поместиться
            // по ширине. Градиент у края показывает, что с этой
            // стороны есть ещё вкладки.
            ScrollEdgeFades(
              color: colorScheme.surface,
              child: Container(
                color: colorScheme.surface,
                child: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  // start, а не startOffset: последний добавляет 52 px слева.
                  tabAlignment: TabAlignment.start,
                  padding: EdgeInsets.zero,
                  indicatorColor: colorScheme.primary,
                  labelColor: colorScheme.primary,
                  unselectedLabelColor: colorScheme.onSurfaceVariant,
                  indicatorWeight: 3,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  labelStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                  unselectedLabelStyle: const TextStyle(fontSize: 11),
                  // Высота меньше стандартной: метки ближе к полосе
                  // индикатора, но не вплотную.
                  tabs: const [
                    Tab(text: 'Тесты', height: 36),
                    Tab(text: 'УДО', height: 36),
                    Tab(text: 'Обслуживание', height: 36),
                    Tab(text: 'Обитатели', height: 36),
                    Tab(text: 'Заметки', height: 36),
                    Tab(text: 'Справочник', height: 36),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  TestsTab(
                    key: _testsKey, // <--- ПРИВЯЗЫВАЕМ KEY
                    db: widget.db,
                    aquariumId: _currentAquarium.id,
                    showAll: _showAll,
                    onShowAllChanged: _onShowAllChanged,
                  ),
                  FertilizersTab(
                    key: _fertilizersKey, // <--- ПРИВЯЗЫВАЕМ KEY
                    db: widget.db,
                    aquariumId: _currentAquarium.id,
                    showAll: _showAll,
                    onShowAllChanged: _onShowAllChanged,
                  ),
                  MaintenanceTab(
                    key: _maintenanceKey, // <--- ПРИВЯЗЫВАЕМ KEY
                    db: widget.db,
                    aquariumId: _currentAquarium.id,
                    showAll: _showAll,
                    onShowAllChanged: _onShowAllChanged,
                  ),
                  HydrobiontsTab(
                    key: _hydrobiontsKey, // <--- ПРИВЯЗЫВАЕМ KEY
                    db: widget.db,
                    aquariumId: _currentAquarium.id,
                    showAll: _showAll,
                    onShowAllChanged: _onShowAllChanged,
                  ),
                  NotesTab(
                    key: _notesKey, // <--- ПРИВЯЗЫВАЕМ KEY
                    db: widget.db,
                    aquariumId: _currentAquarium.id,
                    showAll: _showAll,
                    onShowAllChanged: _onShowAllChanged,
                  ),
                  const EncyclopediaTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Кастомный локатор FAB...
class _StaticFabLocation extends FloatingActionButtonLocation {
  final double bottomMargin;
  final double rightMargin;

  const _StaticFabLocation({
    this.bottomMargin = 60.0,
    this.rightMargin = 60.0,
  });

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final fabSize = scaffoldGeometry.floatingActionButtonSize;
    final dx = scaffoldGeometry.scaffoldSize.width - fabSize.width - rightMargin;
    final dy = scaffoldGeometry.scaffoldSize.height - fabSize.height - bottomMargin;
    return Offset(dx, dy);
  }

  @override
  String toString() {
    return '_StaticFabLocation(bottomMargin: $bottomMargin, rightMargin: $rightMargin)';
  }
}