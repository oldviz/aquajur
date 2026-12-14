// lib/screens/tabs/tests_tab.dart
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/catalog.dart';
import '../../core/util.dart';
import '../../database/app_database.dart';
import '../../services/active_test_manager.dart';
import '../../services/uhe_engine.dart';
import '../../services/ui_refresh_signal.dart';
import '../test_history_chart_screen.dart';
import '../uhe_timer_screen.dart';
import '../uhe_color_comparison_screen.dart';
import '../../widgets/compact_event_tile.dart';
import '../../widgets/event_tab_view.dart';
import '../../widgets/wizard_form_sheet.dart';
import 'forms/test_form.dart';

/// Функция открытия формы теста, возвращающая дату.
/// Выбор типа — нижняя шторка; шаг деталей — по центру над клавиатурой.
Future<DateTime?> showTestForm(
  BuildContext ctx,
  AppDatabase db,
  String aquariumId, {
  WaterTest? existing,
  String? presetTypeId,
}) async {
  final result = await showWizardFormSheet<DateTime?>(
    ctx,
    (context, wizard) => TestForm(
      db: db,
      aquariumId: aquariumId,
      existing: existing,
      presetTypeId: presetTypeId,
      wizard: wizard,
    ),
    centerDetails: true,
  );
  return result;
}

class TestsTab extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;

  const TestsTab({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.showAll,
    required this.onShowAllChanged,
  });

  @override
  State<TestsTab> createState() => TestsTabState();
}

class TestsTabState extends State<TestsTab> {
  DateTime? _forcedDate;

  // === ФИЛЬТР ПО ТИПУ ТЕСТА ===
  String? _filterTypeId;
  String? _filterTypeName;

  late Stream<List<WaterTestWithTypeName>> _testsStream;

  @override
  void initState() {
    super.initState();
    _testsStream = widget.db.watchTests(widget.aquariumId);
  }

  @override
  void didUpdateWidget(covariant TestsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aquariumId != widget.aquariumId) {
      _testsStream = widget.db.watchTests(widget.aquariumId);
    }
  }

  void navigateToDate(DateTime date) {
    setState(() {
      _forcedDate = date;
    });
  }

  void _applyFilter(String typeId, String typeName) {
    setState(() {
      _filterTypeId = typeId;
      _filterTypeName = typeName;
      _forcedDate = null;
    });
  }

  void _clearFilter() {
    setState(() {
      _filterTypeId = null;
      _filterTypeName = null;
    });
  }

  String _formatSignedRemaining(int seconds) {
    final sign = seconds < 0 ? '-' : '';
    final absSeconds = seconds.abs();
    final m = absSeconds ~/ 60;
    final s = absSeconds % 60;
    return '$sign$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _handleOpenForm({
    WaterTest? existing,
    String? presetTypeId,
  }) async {
    final newDate = await showTestForm(
      context,
      widget.db,
      widget.aquariumId,
      existing: existing,
      presetTypeId: presetTypeId,
    );
    if (newDate != null && mounted) {
      setState(() {
        _forcedDate = newDate;
      });
    }
  }

  /// Пересылает все тесты за выбранный день текстом: шапка (аквариум,
  /// литраж, дата запуска, дата тестов), далее одна строка — один тест
  /// (только латинская аббревиатура). Фильтр по типу не учитывается:
  /// делятся все тесты дня.
  Future<void> _shareDay(
    DateTime day,
    List<WaterTestWithTypeName> allItems,
  ) async {
    final items = allItems
        .where((i) {
          final d = i.test.testDate;
          return d.year == day.year &&
              d.month == day.month &&
              d.day == day.day;
        })
        .toList()
      ..sort((a, b) =>
          a.typeName.toLowerCase().compareTo(b.typeName.toLowerCase()));
    if (items.isEmpty) return;

    final aquarium = await widget.db.getAquariumById(widget.aquariumId);
    final dateStr = DateFormat('dd.MM.yyyy').format(day);
    final header = StringBuffer(aquarium?.name ?? 'Аквариум');
    if (aquarium != null) {
      header.write(', ${aquarium.volume} л');
      final launch = aquarium.launchDate;
      if (launch != null) {
        header.write(', запущен ${DateFormat('dd.MM.yyyy').format(launch)}');
      }
    }
    final buffer = StringBuffer('$header\nТесты воды за $dateStr:');
    for (final item in items) {
      final parts = Catalog.splitTypeLabel(item.typeName);
      final label = parts.code.isEmpty ? item.typeName : parts.code;
      buffer.write('\n$label: ${normalizeTestValue(item.test.value)}');
    }
    await SharePlus.instance.share(ShareParams(text: buffer.toString()));
  }

  /// Открывает экран графика истории конкретного теста
  void _openChart(String testTypeId, String testName) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TestHistoryChartScreen(
          db: widget.db,
          aquariumId: widget.aquariumId,
          testTypeId: testTypeId,
          testName: testName,
        ),
      ),
    );
  }

  /// Останавливает таймер и сохраняет результат теста.
  Future<void> _saveTestResult(
    BuildContext ctx,
    String testKey,
    UheTestConfig config,
    double resultValue,
  ) async {
    ActiveTestManager.instance.stopTest(testKey);

    final types = await widget.db.watchTestTypes().first;

    // Ищем тип по коду, а не по подстроке: 'pH5', 'FeCh', 'ПО' и т.п.
    // Сначала точное совпадение кода, затем через алиасы движка.
    String? typeId;
    for (final t in types) {
      final code = Catalog.splitTypeLabel(t.name).code.toUpperCase();
      if (code == testKey.toUpperCase()) {
        typeId = t.id;
        break;
      }
    }
    if (typeId == null) {
      for (final t in types) {
        if (UheEngine.resolveKey(t.name) == testKey) {
          typeId = t.id;
          break;
        }
      }
    }
    if (typeId == null) return;

    final now = DateTime.now();
    await widget.db.saveTest(
      widget.aquariumId,
      null,
      typeId,
      resultValue.toStringAsFixed(2),
      now,
    );

    UiRefreshSignal.instance.triggerRefresh();

    if (mounted) {
      setState(() {
        _forcedDate = now;
      });
    }

    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: Text(
            '${config.name}: ${resultValue.toStringAsFixed(2)} '
            '${config.unit} сохранено',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _openTestTile(
    BuildContext ctx,
    String testKey,
    UheTestConfig config,
    bool isOverdue,
  ) async {
    if (isOverdue) {
      ActiveTestManager.instance.stopTest(testKey);

      final result = await Navigator.push<double>(
        ctx,
        MaterialPageRoute(
          builder: (_) => UheColorComparisonScreen(
            testName: testKey,
            displayName: config.name,
          ),
        ),
      );

      if (result != null && ctx.mounted) {
        await _saveTestResult(ctx, testKey, config, result);
      }
      return;
    }

    await Navigator.push(
      ctx,
      MaterialPageRoute(
        builder: (_) => UheTimerScreen(
          testName: config.name,
          testKey: testKey,
          onComplete: (double resultValue) async {
            await _saveTestResult(ctx, testKey, config, resultValue);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<WaterTestWithTypeName>>(
      stream: _testsStream,
      builder: (_, snapshot) {
        final allHistoryItems = snapshot.data ?? [];

        final filteredItems = _filterTypeId == null
            ? allHistoryItems
            : allHistoryItems
                .where((item) => item.test.testTypeId == _filterTypeId)
                .toList();

        return AnimatedBuilder(
          animation: ActiveTestManager.instance,
          builder: (ctx, __) {
            final activeKeys = ActiveTestManager.instance.getActiveKeys();
            final runningTests = activeKeys;

            final bool effectiveShowAll =
                _filterTypeId != null || widget.showAll;

            final ValueChanged<bool> effectiveOnShowAllChanged =
                _filterTypeId != null ? (_) {} : widget.onShowAllChanged;

            return Column(
              children: [
                if (_filterTypeId != null) _buildFilterBanner(ctx),

                // Бегущие тесты
                if (runningTests.isNotEmpty) ...[
                  ...runningTests
                      .map((testKey) => _buildRunningTestTile(ctx, testKey)),
                  Container(
                    height: 8,
                    color: Theme.of(ctx)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                  ),
                ],

                Expanded(
                  child: EventTabView<WaterTestWithTypeName>(
                    items: filteredItems,
                    emptyMessage: _filterTypeId != null
                        ? 'Нет записей по этому тесту'
                        : 'Тестов пока нет',
                    showAll: effectiveShowAll,
                    onShowAllChanged: effectiveOnShowAllChanged,
                    getDate: (item) => item.test.testDate,
                    getItemLabel: (item) => item.typeName,
                    forcedDate: _forcedDate,
                    onShareDay: (day) => _shareDay(day, allHistoryItems),
                    itemBuilder: (ctx, item) {
                      final parts = Catalog.splitTypeLabel(item.typeName);
                      return CompactEventTile(
                        leading: EventCodeLabel(text: parts.code),
                        title:
                            parts.name.isEmpty ? parts.code : parts.name,
                        value: normalizeTestValue(item.test.value),
                        onEdit: () => _handleOpenForm(existing: item.test),
                        onDelete: () =>
                            widget.db.softDeleteTest(item.test.id),
                        onSortByType: () => _applyFilter(
                          item.test.testTypeId,
                          item.typeName,
                        ),
                        sortLabel: 'Динамика по ${parts.code}',
                        onShowChart: () =>
                            _openChart(item.test.testTypeId, item.typeName),
                        chartLabel: 'График ${parts.code}',
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildFilterBanner(BuildContext ctx) {
    final cs = Theme.of(ctx).colorScheme;
    final parts = Catalog.splitTypeLabel(_filterTypeName ?? '');
    final displayLabel =
        parts.code.isNotEmpty ? parts.code : _filterTypeName!;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        border: Border(bottom: BorderSide(color: cs.outlineVariant, width: 1)),
      ),
      child: Row(
        children: [
          Icon(Icons.filter_list, size: 18, color: cs.onPrimaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Показана динамика: $displayLabel',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onPrimaryContainer,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton.icon(
            onPressed: _clearFilter,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Сбросить'),
            style: TextButton.styleFrom(
              foregroundColor: cs.onPrimaryContainer,
              minimumSize: Size.zero,
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRunningTestTile(BuildContext ctx, String testKey) {
    final config = UheEngine.configs[testKey];
    if (config == null) return const SizedBox.shrink();

    final remaining =
        ActiveTestManager.instance.signedRemainingSeconds(testKey);
    final isOverdue = remaining < 0;
    final timeStr = _formatSignedRemaining(remaining);

    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Icon(Icons.science, color: Theme.of(ctx).colorScheme.primary),
      title: Text(
        config.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        'Идет реакция...',
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(ctx).colorScheme.outline,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            timeStr,
            style: TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: isOverdue
                  ? Colors.redAccent
                  : Theme.of(ctx).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: isOverdue ? Colors.redAccent : null,
            ),
            onPressed: () =>
                _openTestTile(ctx, testKey, config, isOverdue),
          ),
        ],
      ),
      onTap: () => _openTestTile(ctx, testKey, config, isOverdue),
    );
  }
}