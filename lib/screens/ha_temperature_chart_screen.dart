// lib/screens/ha_temperature_chart_screen.dart
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/ha_service.dart';
import '../services/sls_service.dart';
import '../services/sls_temperature_archive.dart';

enum _ChartRange { hours24, days7, days30 }

class HaTemperatureChartScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;

  const HaTemperatureChartScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<HaTemperatureChartScreen> createState() =>
      _HaTemperatureChartScreenState();
}

class _HaTemperatureChartScreenState extends State<HaTemperatureChartScreen> {
  _ChartRange _range = _ChartRange.hours24;
  bool _loading = true;
  String? _error;
  List<HaTemperaturePoint> _points = const [];

  // === Навигация по периодам ===
  // 0 = самые свежие данные, 1 = на один период назад и т.д.
  int _offset = 0;
  DateTime? _windowStart;
  DateTime? _windowEnd;
  String _periodLabel = '';

  // Полный диапазон данных (фиксируется после загрузки)
  double _dataMinX = 0;
  double _dataMaxX = 1;

  // Видимая область (пан/зум)
  double _viewMinX = 0;
  double _viewMaxX = 1;

  // Состояние жеста
  double _gestureStartMinX = 0;
  double _gestureStartMaxX = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ============================================================
  // Вычисление окон периодов
  // ============================================================
  DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _endOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59);

  /// Последний понедельник (включая сегодня, если сегодня понедельник).
  DateTime _lastMonday(DateTime from) {
    var d = _startOfDay(from);
    while (d.weekday != DateTime.monday) {
      d = d.subtract(const Duration(days: 1));
    }
    return d;
  }

  String _formatDate(DateTime d) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}';
  }

  String _formatDateFull(DateTime d) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}.${d.year}';
  }

  String _monthName(DateTime d) {
    const names = [
      'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
      'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
    ];
    return names[d.month - 1];
  }

  /// Возвращает окно [start, end] и подпись для выбранного диапазона и смещения.
  ({DateTime start, DateTime end, String label}) _windowFor(
    _ChartRange range,
    int offset,
  ) {
    final now = DateTime.now();
    switch (range) {
      case _ChartRange.hours24:
        if (offset == 0) {
          return (
            start: now.subtract(const Duration(hours: 24)),
            end: now,
            label: 'Последние 24 часа',
          );
        }
        // Календарные сутки: сегодня - offset дней, с 00:00 до 23:59.
        final day = _startOfDay(now).subtract(Duration(days: offset));
        return (
          start: day,
          end: _endOfDay(day),
          label: _formatDateFull(day),
        );

      case _ChartRange.days7:
        if (offset == 0) {
          return (
            start: now.subtract(const Duration(days: 7)),
            end: now,
            label: 'Последние 7 дней',
          );
        }
        final thisMonday = _lastMonday(now);
        if (offset == 1) {
          // С последнего понедельника по текущий день.
          return (
            start: thisMonday,
            end: _endOfDay(now),
            label: '${_formatDate(thisMonday)} – ${_formatDate(now)}',
          );
        }
        // Полные недели: ПН 00:00 – ВС 23:59.
        final start =
            thisMonday.subtract(Duration(days: 7 * (offset - 1)));
        final end = _endOfDay(start.add(const Duration(days: 6)));
        return (
          start: start,
          end: end,
          label: '${_formatDate(start)} – ${_formatDate(end)}',
        );

      case _ChartRange.days30:
        if (offset == 0) {
          return (
            start: now.subtract(const Duration(days: 31)),
            end: now,
            label: 'Последний 31 день',
          );
        }
        final firstOfThis = DateTime(now.year, now.month, 1);
        if (offset == 1) {
          // С 1 числа текущего месяца по текущий день.
          return (
            start: firstOfThis,
            end: _endOfDay(now),
            label: '${_monthName(now)} ${now.year}',
          );
        }
        // Полные месяцы: 1 число – последнее число.
        // DateTime сам нормализует месяц/год при отрицательных значениях.
        final target = DateTime(now.year, now.month - (offset - 1), 1);
        final nextMonth = (target.month == 12)
            ? DateTime(target.year + 1, 1, 1)
            : DateTime(target.year, target.month + 1, 1);
        final lastDay = nextMonth.subtract(const Duration(days: 1));
        return (
          start: target,
          end: _endOfDay(lastDay),
          label: '${_monthName(target)} ${target.year}',
        );
    }
  }

  // ============================================================
  // Загрузка данных
  // ============================================================
  Future<void> _load() async {
    final window = _windowFor(_range, _offset);
    setState(() {
      _loading = true;
      _error = null;
      _periodLabel = window.label;
    });

    // SLS-бэкенд: история — из архива приложения; перед чтением
    // забираем кольцевой буфер логгера шлюза (если доступен).
    if (widget.aquarium.smartBackend == 'sls') {
      final globalUrl = await widget.db.getMeta('slsBaseUrl');
      final globalToken = await widget.db.getMeta('slsToken');
      final url =
          SlsService.effective(widget.aquarium.slsBaseUrl, globalUrl);
      final token =
          SlsService.effective(widget.aquarium.slsToken, globalToken);
      final dev = widget.aquarium.slsTempDev?.trim();
      if (url == null || token == null || dev == null || dev.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Датчик температуры не настроен';
        });
        return;
      }
      try {
        await SlsTemperatureArchive.syncFromGateway(
            widget.db, widget.aquarium, url, token);
      } catch (e) {
        debugPrint('SLS: буфер логгера недоступен: $e');
      }
      final rows = await widget.db.temperatureReadingsFor(
        widget.aquarium.id,
        since: window.start,
        until: window.end,
      );
      if (!mounted) return;
      setState(() {
        _points = [
          for (final r in rows)
            HaTemperaturePoint(time: r.time, value: r.value),
        ];
        _windowStart = window.start;
        _windowEnd = window.end;
        _loading = false;
        _initViewport();
      });
      return;
    }

    // Учитываем и локальные настройки аквариума, и глобальные из настроек приложения
    final globalUrl = await widget.db.getMeta('haBaseUrl');
    final globalToken = await widget.db.getMeta('haToken');
    final url = HaService.effective(widget.aquarium.haBaseUrl, globalUrl);
    final token = HaService.effective(widget.aquarium.haAccessToken, globalToken);
    final entityId = widget.aquarium.haTempEntityId?.trim();

    if (url == null ||
        url.isEmpty ||
        token == null ||
        token.isEmpty ||
        entityId == null ||
        entityId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Датчик температуры не настроен';
      });
      return;
    }

    try {
      final points = await HaService.fetchTemperatureHistory(
        url,
        token,
        entityId,
        window.start,
        until: window.end,
      );
      if (!mounted) return;
      setState(() {
        _points = points;
        _windowStart = window.start;
        _windowEnd = window.end;
        _loading = false;
        _initViewport();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось загрузить историю: $e';
      });
    }
  }

  void _prevPeriod() {
    _offset++;
    _load();
  }

  void _nextPeriod() {
    if (_offset <= 0) return;
    _offset--;
    _load();
  }

  // ============================================================
  // Вьюпорт (пан/зум)
  // ============================================================
  void _initViewport() {
    final s = _windowStart;
    final e = _windowEnd;
    if (s != null && e != null && e.isAfter(s)) {
      // Ось отражает выбранный календарный период целиком,
      // даже если данных за него меньше.
      _dataMinX = s.millisecondsSinceEpoch.toDouble();
      _dataMaxX = e.millisecondsSinceEpoch.toDouble();
    } else if (_points.isEmpty) {
      _dataMinX = 0;
      _dataMaxX = 1;
    } else {
      _dataMinX = _points.first.time.millisecondsSinceEpoch.toDouble();
      _dataMaxX = _points.last.time.millisecondsSinceEpoch.toDouble();
      if (_dataMaxX <= _dataMinX) _dataMaxX = _dataMinX + 1;
    }
    _viewMinX = _dataMinX;
    _viewMaxX = _dataMaxX;
  }

  void _resetViewport() {
    setState(() {
      _viewMinX = _dataMinX;
      _viewMaxX = _dataMaxX;
    });
  }

  double get _dataSpanMs => math.max(_dataMaxX - _dataMinX, 1.0);

  double get _minSpanMs => math.max(
        _dataSpanMs / 500,
        const Duration(minutes: 2).inMilliseconds.toDouble(),
      );

  bool get _isZoomed => (_viewMaxX - _viewMinX) < (_dataSpanMs - 1);

  double _plotWidth() {
    final w = MediaQuery.of(context).size.width;
    return math.max(w - 32 - 44, 100.0);
  }

  void _onScaleStart(ScaleStartDetails details) {
    _gestureStartMinX = _viewMinX;
    _gestureStartMaxX = _viewMaxX;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final startSpan = _gestureStartMaxX - _gestureStartMinX;
    if (details.scale != 1.0) {
      var newSpan = startSpan / details.scale;
      newSpan = newSpan.clamp(_minSpanMs, _dataSpanMs);
      final center = (_gestureStartMinX + _gestureStartMaxX) / 2;
      _applyViewport(center - newSpan / 2, center + newSpan / 2);
    } else {
      final currentSpan = _viewMaxX - _viewMinX;
      final dxData =
          -details.focalPointDelta.dx * currentSpan / _plotWidth();
      _applyViewport(_viewMinX + dxData, _viewMaxX + dxData);
    }
  }

  void _applyViewport(double min, double max) {
    var span = max - min;
    span = span.clamp(_minSpanMs, _dataSpanMs);
    final center = (min + max) / 2;
    var newMin = center - span / 2;
    var newMax = center + span / 2;
    if (newMin < _dataMinX) {
      newMin = _dataMinX;
      newMax = newMin + span;
    }
    if (newMax > _dataMaxX) {
      newMax = _dataMaxX;
      newMin = newMax - span;
    }
    if (newMin < _dataMinX) newMin = _dataMinX;
    setState(() {
      _viewMinX = newMin;
      _viewMaxX = newMax;
    });
  }

  // ============================================================
  // Оси и график
  // ============================================================
  double get _xIntervalMs {
    final span = _viewMaxX - _viewMinX;
    const candidates = [
      Duration(minutes: 1),
      Duration(minutes: 2),
      Duration(minutes: 5),
      Duration(minutes: 10),
      Duration(minutes: 15),
      Duration(minutes: 30),
      Duration(hours: 1),
      Duration(hours: 2),
      Duration(hours: 3),
      Duration(hours: 4),
      Duration(hours: 6),
      Duration(hours: 12),
      Duration(days: 1),
      Duration(days: 2),
      Duration(days: 3),
      Duration(days: 7),
      Duration(days: 14),
    ];
    final target = span / 6;
    for (final c in candidates) {
      if (c.inMilliseconds >= target) return c.inMilliseconds.toDouble();
    }
    return const Duration(days: 30).inMilliseconds.toDouble();
  }

  String _xLabel(double valueMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(valueMs.round());
    String p(int n) => n.toString().padLeft(2, '0');
    final span = _viewMaxX - _viewMinX;
    if (span <= const Duration(hours: 36).inMilliseconds) {
      return '${p(dt.hour)}:${p(dt.minute)}';
    }
    return '${p(dt.day)}.${p(dt.month)}';
  }

  String _tooltipDate(double ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms.round());
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}.${p(dt.month)}.${dt.year} ${p(dt.hour)}:${p(dt.minute)}';
  }

  Widget _xTitleWidget(double value, TitleMeta meta) {
    final span = _viewMaxX - _viewMinX;
    final margin = span * 0.03;
    if (value < _viewMinX + margin || value > _viewMaxX - margin) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        _xLabel(value),
        style: TextStyle(
          fontSize: 10,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  List<FlSpot> _visibleSpots() {
    if (_points.isEmpty) return [];
    final pad = (_viewMaxX - _viewMinX) * 0.05;
    final lo = _viewMinX - pad;
    final hi = _viewMaxX + pad;
    final spots = <FlSpot>[];
    FlSpot? before;
    for (final p in _points) {
      final ms = p.time.millisecondsSinceEpoch.toDouble();
      if (ms > hi) break;
      if (ms >= lo) {
        spots.add(FlSpot(ms, p.value));
      } else {
        before = FlSpot(ms, p.value);
      }
    }
    if (before != null) spots.insert(0, before);
    return spots;
  }

  ({double min, double max, double avg})? get _stats {
    if (_points.isEmpty) return null;
    var mn = _points.first.value;
    var mx = _points.first.value;
    var sum = 0.0;
    for (final p in _points) {
      sum += p.value;
      if (p.value < mn) mn = p.value;
      if (p.value > mx) mx = p.value;
    }
    return (min: mn, max: mx, avg: sum / _points.length);
  }

  Widget _buildChart(ColorScheme cs) {
    final spots = _visibleSpots();
    if (spots.isEmpty) {
      return const Center(child: Text('Нет данных'));
    }
    final ys = spots.map((s) => s.y);
    final dataMinY = ys.reduce(math.min);
    final dataMaxY = ys.reduce(math.max);
    final yPad = math.max((dataMaxY - dataMinY) * 0.15, 0.3);
    final minY = dataMinY - yPad;
    final maxY = dataMaxY + yPad;
    final yInterval = math.max((maxY - minY) / 4, 0.2);
    
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: _onScaleStart,
      onScaleUpdate: _onScaleUpdate,
      onDoubleTap: _resetViewport,
      child: LineChart(
        LineChartData(
          minX: _viewMinX,
          maxX: _viewMaxX,
          minY: minY,
          maxY: maxY,
          clipData: const FlClipData.all(),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              // === ИСПРАВЛЕНИЕ 1: Тултип не уходит за границы экрана ===
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (touched) => touched
                  .map(
                    (bar) => LineTooltipItem(
                      // === ИСПРАВЛЕНИЕ 2: Добавлена дата и время ===
                      '${bar.y.toStringAsFixed(1)} °C\n${_tooltipDate(bar.x)}',
                      TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: yInterval,
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: yInterval,
                getTitlesWidget: (value, meta) => Text(
                  value.toStringAsFixed(1),
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: _xIntervalMs,
                reservedSize: 24,
                getTitlesWidget: _xTitleWidget,
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              barWidth: 2,
              color: cs.primary,
              dotData: FlDotData(show: spots.length <= 48),
              belowBarData: BarAreaData(
                show: true,
                color: cs.primary.withValues(alpha: 0.08),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, double value, ColorScheme cs) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          '${value.toStringAsFixed(1)} °C',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: cs.primary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stats = _stats;

    return Scaffold(
      appBar: AppBar(
        title: Text('Температура: ${widget.aquarium.name}'),
        actions: [
          if (_isZoomed)
            IconButton(
              icon: const Icon(Icons.zoom_out_map),
              tooltip: 'Сбросить масштаб',
              onPressed: _resetViewport,
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
            tooltip: 'Обновить',
          ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.of(context).viewPadding.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_ChartRange>(
              segments: const [
                ButtonSegment(
                  value: _ChartRange.hours24,
                  label: Text('24 часа'),
                ),
                ButtonSegment(
                  value: _ChartRange.days7,
                  label: Text('7 дней'),
                ),
                ButtonSegment(
                  value: _ChartRange.days30,
                  label: Text('30 дней'),
                ),
              ],
              selected: {_range},
              onSelectionChanged: (s) {
                setState(() {
                  _range = s.first;
                  _offset = 0; // при смене диапазона возвращаемся к свежим данным
                });
                _load();
              },
            ),
            const SizedBox(height: 4),
            // Навигация по периодам
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Раньше',
                  onPressed: _loading ? null : _prevPeriod,
                ),
                Expanded(
                  child: Text(
                    _periodLabel,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Позже',
                  onPressed: (_loading || _offset <= 0) ? null : _nextPeriod,
                ),
              ],
            ),
            Text(
              'График можно листать пальцем и масштабировать щипком. '
              'Двойной тап — сброс.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            if (stats != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _stat('Мин', stats.min, cs),
                  _stat('Средн', stats.avg, cs),
                  _stat('Макс', stats.max, cs),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.error),
                          ),
                        )
                      : _points.length < 2
                          ? Center(
                              child: Text(
                                'Нет данных за период',
                                style:
                                    TextStyle(color: cs.onSurfaceVariant),
                              ),
                            )
                          : _buildChart(cs),
            ),
          ],
        ),
      ),
    );
  }
}