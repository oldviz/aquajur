// lib/screens/test_history_chart_screen.dart
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:drift/drift.dart' hide Column;
import '../database/app_database.dart';

class _Point {
  final DateTime time;
  final double value;
  const _Point(this.time, this.value);
}

enum _Range { days30, days90, all }

class TestHistoryChartScreen extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final String testTypeId;
  final String testName;

  const TestHistoryChartScreen({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.testTypeId,
    required this.testName,
  });

  @override
  State<TestHistoryChartScreen> createState() =>
      _TestHistoryChartScreenState();
}

class _TestHistoryChartScreenState extends State<TestHistoryChartScreen> {
  _Range _range = _Range.days90;
  bool _loading = true;
  List<_Point> _all = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await (widget.db.select(widget.db.waterTests)
            ..where((t) =>
                t.aquariumId.equals(widget.aquariumId) &
                t.testTypeId.equals(widget.testTypeId) &
                t.deleted.equals(false)))
          .get();

      final points = <_Point>[];
      for (final r in rows) {
        final v = double.tryParse(r.value.trim().replaceAll(',', '.'));
        if (v == null) continue;
        points.add(_Point(r.testDate, v));
      }
      points.sort((a, b) => a.time.compareTo(b.time));

      if (!mounted) return;
      setState(() {
        _all = points;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<_Point> get _points {
    if (_range == _Range.all || _all.isEmpty) return _all;
    final days = _range == _Range.days30 ? 30 : 90;
    final since = DateTime.now().subtract(Duration(days: days));
    return _all.where((p) => !p.time.isBefore(since)).toList();
  }

  ({double min, double max, double avg, double last})? get _stats {
    final pts = _points;
    if (pts.isEmpty) return null;
    var mn = pts.first.value;
    var mx = pts.first.value;
    var sum = 0.0;
    for (final p in pts) {
      sum += p.value;
      if (p.value < mn) mn = p.value;
      if (p.value > mx) mx = p.value;
    }
    return (min: mn, max: mx, avg: sum / pts.length, last: pts.last.value);
  }

  String _fmt(double v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('0') && !s.endsWith('.00')
        ? v.toStringAsFixed(1)
        : s;
  }

  String _xLabel(double ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms.round());
    String p(int n) => n.toString().padLeft(2, '0');
    final days = _range == _Range.days30 ? 30 : 90;
    final spanDays = _range == _Range.all
        ? math.max(
            1,
            (_all.last.time.difference(_all.first.time).inHours / 24).ceil())
        : days;
    if (spanDays > 400) {
      return '${p(dt.month)}.${dt.year.toString().substring(2)}';
    }
    return '${p(dt.day)}.${p(dt.month)}';
  }

  Widget _buildChart(ColorScheme cs) {
    final pts = _points;
    final spots = [
      for (final p in pts)
        FlSpot(p.time.millisecondsSinceEpoch.toDouble(), p.value),
    ];

    final values = spots.map((s) => s.y).toList();
    final dataMin = values.reduce(math.min);
    final dataMax = values.reduce(math.max);

    final minX = spots.first.x;
    final maxX = spots.last.x;
    final spanX = (maxX - minX) == 0 ? 86400000.0 : (maxX - minX);

    final padY = math.max((dataMax - dataMin) * 0.2, 0.2);
    final yInterval = math.max((dataMax - dataMin + 2 * padY) / 4, 0.1);

    return LineChart(
      LineChartData(
        minX: minX - spanX * 0.02,
        maxX: maxX + spanX * 0.02,
        minY: dataMin - padY,
        maxY: dataMax + padY,
        clipData: const FlClipData.all(),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (touched) => touched
                .map(
                  (bar) => LineTooltipItem(
                    '${_fmt(bar.y)}\n${_dateOf(bar.x)}',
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
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 42,
              interval: yInterval,
              getTitlesWidget: (value, meta) => Text(
                _fmt(value),
                style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: spanX / 5,
              getTitlesWidget: (value, meta) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _xLabel(value),
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ),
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
            dotData: FlDotData(show: pts.length <= 60),
            belowBarData: BarAreaData(
              show: true,
              color: cs.primary.withValues(alpha: 0.08),
            ),
          ),
        ],
      ),
    );
  }

  String _dateOf(double ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms.round());
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}.${p(dt.month)}.${dt.year} ${p(dt.hour)}:${p(dt.minute)}';
  }

  Widget _stat(String label, double value, ColorScheme cs) {
    return Column(
      children: [
        Text(label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(
          _fmt(value),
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
    final pts = _points;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.testName),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Обновить',
            onPressed: _loading ? null : _load,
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
            SegmentedButton<_Range>(
              segments: const [
                ButtonSegment(value: _Range.days30, label: Text('30 дней')),
                ButtonSegment(value: _Range.days90, label: Text('90 дней')),
                ButtonSegment(value: _Range.all, label: Text('Всё')),
              ],
              selected: {_range},
              onSelectionChanged: (s) => setState(() => _range = s.first),
            ),
            const SizedBox(height: 12),
            if (stats != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _stat('Последн.', stats.last, cs),
                  _stat('Мин', stats.min, cs),
                  _stat('Средн.', stats.avg, cs),
                  _stat('Макс', stats.max, cs),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : pts.length < 2
                      ? Center(
                          child: Text(
                            'Нужно минимум 2 измерения для графика\n'
                            '(сейчас: ${pts.length})',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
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