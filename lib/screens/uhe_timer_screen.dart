// lib/screens/uhe_timer_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../services/active_test_manager.dart';
import '../services/ph_range.dart';
import '../services/uhe_engine.dart';
import 'uhe_color_comparison_screen.dart';

class UheTimerScreen extends StatefulWidget {
  final String testName;
  final String testKey;

  // Колбэк для вызова снаружи при завершении измерения
  final Function(double) onComplete;

  const UheTimerScreen({
    super.key,
    required this.testName,
    required this.testKey,
    required this.onComplete,
  });

  @override
  State<UheTimerScreen> createState() => _UheTimerScreenState();
}

class _UheTimerScreenState extends State<UheTimerScreen> {
  final _manager = ActiveTestManager.instance;

  PhRange _phRange = PhRange.ph5;

  /// pH — особый случай: диапазон выбирается переключателем,
  /// таймер не нужен (реакция мгновенная, как в оригинале UHE).
  bool get _isPh => PhRanges.isPhKey(widget.testKey);

  UheTestConfig get _config => _isPh
      ? UheEngine.configs[_phRange.engineKey]!
      : UheEngine.getConfigByCatalogName(widget.testName)!;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    if (_isPh) _loadPhRange();
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _loadPhRange() async {
    final range = await PhRanges.load();
    if (!mounted) return;
    setState(() => _phRange = range);
  }

  Future<void> _setPhRange(PhRange range) async {
    setState(() => _phRange = range);
    await PhRanges.save(range);
  }

  String _formatRemaining(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Widget _rangeSwitcher() {
    return SegmentedButton<PhRange>(
      showSelectedIcon: false,
      segments: [
        for (final range in PhRange.values)
          ButtonSegment(
            value: range,
            label: Text(
              range.label,
              style: const TextStyle(fontSize: 11),
            ),
          ),
      ],
      selected: {_phRange},
      onSelectionChanged: (s) => _setPhRange(s.first),
    );
  }

  Future<void> _openPhTesting() async {
    final result = await Navigator.push<double>(
      context,
      MaterialPageRoute(
        builder: (_) => UheColorComparisonScreen(
          testName: _phRange.engineKey,
          displayName: 'pH',
        ),
      ),
    );
    if (result != null && mounted) {
      widget.onComplete(result);
      Navigator.pop(context);
    }
  }

  Widget _instructionCard(ThemeData theme, String text) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          text,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = _config;
    final mq = MediaQuery.of(context);

    // Нижний отступ = обычный паддинг + высота системной панели навигации
    // + небольшой запас, чтобы кнопка не уходила под кнопки Android.
    final bottomInset = mq.viewPadding.bottom;
    final bodyPadding = EdgeInsets.fromLTRB(16, 16, 16, 24 + bottomInset);

    // === ЭКРАН pH: диапазон + инструкция + переход к сравнению ===
    if (_isPh) {
      return Scaffold(
        // Полей ввода нет: раскладка не должна зависеть от клавиатуры,
        // иначе при переходе с открытой клавиатурой низ экрана
        // «дорисовывается» после её скрытия.
        resizeToAvoidBottomInset: false,
        appBar: AppBar(title: const Text('Тест pH')),
        body: Padding(
          padding: bodyPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _rangeSwitcher(),
              const SizedBox(height: 12),
              Expanded(child: _instructionCard(theme, config.instruction)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _openPhTesting,
                icon: const Icon(Icons.science_outlined),
                label: const Text('ПЕРЕЙТИ К ТЕСТИРОВАНИЮ'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // === ОБЫЧНЫЕ ТЕСТЫ: инструкция + таймер ===
    final availableHeight =
        mq.size.height - kToolbarHeight - bodyPadding.vertical;
    final instructionHeight = (availableHeight * 0.4).clamp(100.0, 360.0);

    return AnimatedBuilder(
      animation: _manager,
      builder: (context, _) {
        final isActive = _manager.hasActiveTest(widget.testKey);
        final remainingStr =
            _formatRemaining(_manager.remainingSeconds(widget.testKey));
        final isFinished = _manager.isFinished(widget.testKey);

        Color timerColor = theme.colorScheme.onSurface;
        if (isActive && !isFinished) {
          timerColor = theme.colorScheme.primary;
        } else if (isFinished) {
          timerColor = Colors.green;
        }

        return Scaffold(
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: Text('Тест ${widget.testName}'),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: Padding(
            padding: bodyPadding,
            child: Column(
              children: [
                SizedBox(
                  height: instructionHeight,
                  child: _instructionCard(theme, config.instruction),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Если места мало — блок становится прокручиваемым,
                      // кнопка никогда не выдавливается за экран.
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(minHeight: constraints.maxHeight),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 180,
                                height: 180,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: timerColor, width: 4),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  remainingStr,
                                  style: TextStyle(
                                    fontSize: 48,
                                    fontWeight: FontWeight.bold,
                                    color: timerColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 32),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  FloatingActionButton.extended(
                                    heroTag:
                                        "btn_start_stop_${widget.testKey}",
                                    onPressed: () {
                                      if (isActive && !isFinished) {
                                        _manager.stopTest(widget.testKey);
                                      } else {
                                        _manager.startTest(
                                          widget.testKey,
                                          widget.testName,
                                          config.waitTimeSeconds,
                                        );
                                      }
                                    },
                                    backgroundColor: (isActive && !isFinished)
                                        ? Colors.orange
                                        : theme.colorScheme.primary,
                                    foregroundColor: Colors.white,
                                    icon: Icon((isActive && !isFinished)
                                        ? Icons.stop
                                        : Icons.play_arrow),
                                    label: Text((isActive && !isFinished)
                                        ? 'СТОП'
                                        : 'СТАРТ'),
                                  ),
                                  const SizedBox(width: 16),
                                  FloatingActionButton.extended(
                                    heroTag: "btn_reset_${widget.testKey}",
                                    onPressed: () {
                                      _manager.resetTest(widget.testKey);
                                    },
                                    backgroundColor:
                                        theme.colorScheme.secondaryContainer,
                                    foregroundColor:
                                        theme.colorScheme.onSecondaryContainer,
                                    icon: const Icon(Icons.replay),
                                    label: const Text('СБРОС'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  final result =
                                      await Navigator.push<double>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          UheColorComparisonScreen(
                                        testName: widget.testKey,
                                        displayName: widget.testName,
                                      ),
                                    ),
                                  );
                                  if (result != null && context.mounted) {
                                    widget.onComplete(result);
                                    Navigator.pop(context);
                                  }
                                },
                                icon: const Icon(Icons.science_outlined),
                                label:
                                    const Text('ПЕРЕЙТИ К ТЕСТИРОВАНИЮ'),
                                style: ElevatedButton.styleFrom(
                                  minimumSize:
                                      const Size(double.infinity, 50),
                                  backgroundColor:
                                      theme.colorScheme.primary,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}