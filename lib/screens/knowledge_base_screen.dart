// lib/screens/knowledge_base_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../database/app_database.dart';
import '../services/supply_filter_service.dart';
import '../widgets/scroll_edge_fades.dart';
import '../widgets/wizard_form_sheet.dart';
import 'tabs/encyclopedia_tab.dart';
import 'tabs/forms/supply_form.dart';
import 'tabs/supplies_tab.dart';

/// «База знаний»: глобальные вкладки, не привязанные к аквариуму.
/// Открывается кнопкой в шапке главного экрана; сюда переехал
/// Справочник из вкладок аквариума. Новые вкладки добавляются здесь.
class KnowledgeBaseScreen extends StatefulWidget {
  final AppDatabase db;

  /// 0 — Справочник, 1 — Запасы (например, по тапу на уведомление).
  final int initialTab;

  const KnowledgeBaseScreen({
    super.key,
    required this.db,
    this.initialTab = 0,
  });

  @override
  State<KnowledgeBaseScreen> createState() => _KnowledgeBaseScreenState();
}

class _KnowledgeBaseScreenState extends State<KnowledgeBaseScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final SupplyFilterService _supplyFilter;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      vsync: this,
    );
    // Перестраиваем FAB при смене вкладки (на Справочнике он скрыт).
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _supplyFilter = SupplyFilterService();
    _supplyFilter.init();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _supplyFilter.dispose();
    super.dispose();
  }

  Future<void> _openSupplyForm() async {
    await showWizardFormSheet<bool>(
      context,
      (ctx, wizard) => SupplyForm(db: widget.db, wizard: wizard),
      centerDetails: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ChangeNotifierProvider<SupplyFilterService>.value(
      value: _supplyFilter,
      child: Scaffold(
        appBar: AppBar(title: const Text('База знаний')),
        floatingActionButton: _tabController.index == 1
            ? FloatingActionButton(
                onPressed: _openSupplyForm,
                tooltip: 'Добавить запас',
                child: const Icon(Icons.add),
              )
            : null,
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              ScrollEdgeFades(
                color: colorScheme.surface,
                child: Container(
                  color: colorScheme.surface,
                  child: TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: EdgeInsets.zero,
                    indicatorColor: colorScheme.primary,
                    labelColor: colorScheme.primary,
                    unselectedLabelColor: colorScheme.onSurfaceVariant,
                    indicatorWeight: 3,
                    labelPadding:
                        const EdgeInsets.symmetric(horizontal: 8),
                    labelStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    unselectedLabelStyle: const TextStyle(fontSize: 11),
                    tabs: const [
                      Tab(text: 'Справочник', height: 36),
                      Tab(text: 'Запасы', height: 36),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    const EncyclopediaTab(),
                    SuppliesTab(db: widget.db),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
