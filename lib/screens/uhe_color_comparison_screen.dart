// lib/screens/uhe_color_comparison_screen.dart
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ph_range.dart';
import '../services/screen_profile_service.dart';
import '../services/uhe_engine.dart';

/// Раскладка пары кювет. Каждое нажатие кнопки поворачивает пару
/// на 90° по часовой стрелке:
/// реактив слева → сверху → справа → снизу → снова слева.
///
/// Пара собирается один раз в горизонтальной раскладке и физически
/// вращается целиком: подписи разворачиваются вместе с кюветами,
/// поэтому в вертикальном положении они читаются «сбоку», как при
/// повороте экрана — взгляд идёт между кюветами.
enum _PairLayout { reagentLeft, reagentTop, reagentRight, reagentBottom }

extension _PairLayoutInfo on _PairLayout {
  String get label {
    switch (this) {
      case _PairLayout.reagentLeft:
        return 'реактив слева';
      case _PairLayout.reagentTop:
        return 'реактив сверху';
      case _PairLayout.reagentRight:
        return 'реактив справа';
      case _PairLayout.reagentBottom:
        return 'реактив снизу';
    }
  }
}

class UheColorComparisonScreen extends StatefulWidget {
  final String testName; // Ключ движка (NO3, K, PH5…PH8 и т.д.)
  final String displayName; // Красивое имя для заголовка

  const UheColorComparisonScreen({
    super.key,
    required this.testName,
    required this.displayName,
  });

  @visibleForTesting
  static void resetLayoutCache() {
    _UheColorComparisonScreenState._cachedTurns = null;
    _UheColorComparisonScreenState._cachedSwapped = null;
  }

  @override
  State<UheColorComparisonScreen> createState() =>
      _UheColorComparisonScreenState();
}

class _UheColorComparisonScreenState extends State<UheColorComparisonScreen> {
  static const _layoutPrefsKey = 'uhe_circle_layout';
  static const _swappedPrefsKey = 'uhe_circle_swapped';

  /// Длительность поворота пары и докрутки иконки — одинаковая,
  /// чтобы кнопка и кюветы двигались синхронно.
  static const _rotateDuration = Duration(milliseconds: 420);
  static const _rotateCurve = Curves.easeInOutCubic;

  /// Кеш сохранённой раскладки в памяти: при повторном входе на экран
  /// кюветы встают на нужное место уже в первом кадре, не дожидаясь
  /// асинхронного чтения SharedPreferences.
  static int? _cachedTurns;
  static bool? _cachedSwapped;

  /// Значение ползунка — notifier, а не setState: при перетаскивании
  /// перестраиваются только круг, результат и сам ползунок, а не весь
  /// экран, иначе ползунок отстаёт от пальца.
  final ValueNotifier<double> _sliderValue = ValueNotifier<double>(50);

  PhRange _phRange = PhRange.ph5;

  /// Монотонный счётчик поворотов: раскладка — остаток от деления на 4,
  /// а угол крутится непрерывно, без скачка на четвёртом шаге.
  int _turns = 0;

  /// Кюветы поменяны местами: реактив справа (в базовой раскладке).
  bool _swapped = false;

  /// Пока сохранённая раскладка не прочитана, пара не рисуется вовсе:
  /// иначе кюветы сначала появляются в положении по умолчанию,
  /// а затем «дёргаются» в сохранённое.
  bool _layoutReady = false;

  _PairLayout get _layout =>
      _PairLayout.values[(_turns + (_swapped ? 2 : 0)) % 4];

  bool get _isPh => PhRanges.isPhKey(widget.testName);

  /// Для pH таблица берётся от выбранного диапазона.
  String get _engineKey => _isPh ? _phRange.engineKey : widget.testName;

  @override
  void initState() {
    super.initState();
    if (_isPh) _loadPhRange();
    final cachedTurns = _cachedTurns;
    if (cachedTurns != null) {
      _turns = cachedTurns;
      _swapped = _cachedSwapped ?? false;
      _layoutReady = true;
    } else {
      _loadLayout();
    }
  }

  @override
  void dispose() {
    _sliderValue.dispose();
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

  Future<void> _loadLayout() async {
    var stored = 0;
    var swapped = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = (prefs.getInt(_layoutPrefsKey) ?? 0) % 4;
      swapped = prefs.getBool(_swappedPrefsKey) ?? false;
    } catch (_) {
      // Настройка не критична — останется раскладка по умолчанию.
    }
    _cachedTurns = stored;
    _cachedSwapped = swapped;
    if (!mounted) return;
    setState(() {
      _turns = stored;
      _swapped = swapped;
      _layoutReady = true;
    });
  }

  Future<void> _rotateLayout() async {
    setState(() => _turns++);
    _cachedTurns = _turns % 4;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_layoutPrefsKey, _turns % 4);
    } catch (_) {}
  }

  Future<void> _swapCuvettes() async {
    setState(() => _swapped = !_swapped);
    _cachedSwapped = _swapped;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_swappedPrefsKey, _swapped);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final screenProfile = context.watch<ScreenProfileService>();

    final config = UheEngine.configs[_engineKey];
    final isTurbidity = config?.turbidity ?? false;
    final unit = config?.unit ?? 'мг/л';
    final layout = _layout;
    final engineKey = _engineKey;
    final amoled = screenProfile.isAmoled;

    ({Color color, double value, double opacity}) calc(double v) =>
        UheEngine.getResult(engineKey, v.round(), amoled: amoled);

    // Белый круг не зависит от ползунка — собирается один раз.
    final whiteCircle = Container(
      width: _CuvettePair.circleSize,
      height: _CuvettePair.circleSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: theme.dividerColor, width: 1),
      ),
    );

    // Нижний отступ учитывает системную панель навигации Android,
    // чтобы кнопка «ГОТОВО» не перекрывалась её кнопками.
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final bodyPadding = EdgeInsets.fromLTRB(24, 16, 24, 20 + bottomInset);

    return Scaffold(
      appBar: AppBar(title: Text('${widget.displayName} Тестирование')),
      body: Padding(
        padding: bodyPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ==========================================================
            // ВЕРХНИЙ БЛОК — прибит к верху, высота фиксирована.
            // Ни переключение диапазона pH, ни поворот кювет, ни длина
            // подписи не сдвигают эти элементы: все отступы постоянные,
            // а тексты живут в боксах с заданной высотой.
            // ==========================================================
            if (_isPh) ...[
              SegmentedButton<PhRange>(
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
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              height: 40,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isTurbidity
                      ? 'Подберите мутность:\nкрест виден так же, как через кювету.'
                      : 'Подберите цвет/интенсивность,\nчтобы совпало с раствором.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 18,
              child: Center(
                child: Text(
                  'Профиль экрана: ${screenProfile.type.label}',
                  maxLines: 1,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PairActionButton(
                    icon: AnimatedRotation(
                      turns: _turns * 0.25,
                      duration: _rotateDuration,
                      curve: _rotateCurve,
                      child: Icon(
                        Icons.rotate_right,
                        size: 18,
                        color: cs.primary,
                      ),
                    ),
                    label: 'Повернуть',
                    tooltip:
                        'Повернуть по часовой стрелке\nСейчас: ${layout.label}',
                    semanticsLabel:
                        'Повернуть кюветы по часовой стрелке, сейчас ${layout.label}',
                    onTap: _rotateLayout,
                  ),
                  const SizedBox(width: 10),
                  _PairActionButton(
                    icon: Icon(
                      Icons.swap_horiz,
                      size: 18,
                      color: cs.primary,
                    ),
                    label: 'Переставить',
                    tooltip: 'Поменять кюветы местами',
                    semanticsLabel: 'Переставить кюветы местами',
                    onTap: _swapCuvettes,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ==========================================================
            // СРЕДНЯЯ ЗОНА — только кюветы. Занимает всё свободное место,
            // при нехватке высоты прокручивается. Поворот пары меняет
            // размер этой зоны, но не двигает верх и низ.
            // ==========================================================
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return RawScrollbar(
                    thumbVisibility: true,
                    interactive: true,
                    thickness: 4,
                    radius: const Radius.circular(2),
                    thumbColor: cs.primary.withValues(alpha: 0.45),
                    trackColor:
                        cs.surfaceContainerHighest.withValues(alpha: 0.5),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(right: 6),
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minHeight: constraints.maxHeight),
                        child: Center(
                          child: _layoutReady
                              ? RepaintBoundary(
                                  child: _CuvettePair(
                                    turns: _turns,
                                    swapped: _swapped,
                                    duration: _rotateDuration,
                                    curve: _rotateCurve,
                                    // Крест компенсирует поворот пары и всегда
                                    // остаётся прямым «+», как в оригинале UHE.
                                    reagentBuilder: (counterAngle) => isTurbidity
                                        ? _CrossedWhiteCircle(
                                            radius: _CuvettePair.circleSize / 2,
                                            crossOpacity: 1.0,
                                            contentAngle: counterAngle,
                                          )
                                        : whiteCircle,
                                    solutionBuilder: (counterAngle) =>
                                        ValueListenableBuilder<double>(
                                      valueListenable: _sliderValue,
                                      builder: (context, v, _) {
                                        final c = calc(v);
                                        return isTurbidity
                                            ? _CrossedWhiteCircle(
                                                radius:
                                                    _CuvettePair.circleSize / 2,
                                                crossOpacity: c.opacity,
                                                contentAngle: counterAngle,
                                              )
                                            : Container(
                                                width:
                                                    _CuvettePair.circleSize,
                                                height:
                                                    _CuvettePair.circleSize,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: c.color,
                                                  border: Border.all(
                                                    color: cs.outlineVariant
                                                        .withValues(alpha: 0.3),
                                                    width: 1,
                                                  ),
                                                ),
                                              );
                                      },
                                    ),
                                  ),
                                )
                              : const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: SizedBox(
                                    width: _CuvettePair.baseWidth,
                                    height: _CuvettePair.baseHeight,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // ==========================================================
            // НИЖНИЙ БЛОК — ползунок, результат и «ГОТОВО» всегда на
            // одном и том же месте, независимо от раскладки кювет.
            // ==========================================================
            const SizedBox(height: 8),
            ValueListenableBuilder<double>(
              valueListenable: _sliderValue,
              builder: (context, v, _) => Slider(
                value: v,
                min: 0,
                max: 100,
                divisions: 100,
                label: calc(v).value.toStringAsFixed(2),
                onChanged: (v) => _sliderValue.value = v,
              ),
            ),
            const SizedBox(height: 4),
            RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _sliderValue,
                builder: (context, v, _) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: cs.primary),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${calc(v).value.toStringAsFixed(2)} $unit',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () =>
                  Navigator.pop(context, calc(_sliderValue.value).value),
              icon: const Icon(Icons.check),
              label: const Text('ГОТОВО'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Пара кювет, которая плавно вращается целиком.
///
/// Базовая раскладка всегда горизонтальная: реактив слева, вода справа,
/// подписи под кругами. При `swapped` кюветы плавно проезжают сквозь
/// друг друга и занимают слоты соседа. Весь блок поворачивается на
/// `turns × 90°`, поэтому подписи автоматически оказываются сбоку
/// и повёрнутыми, а кюветы меняются местами по часовой стрелке.
///
/// Габаритный бокс пересчитывается каждый кадр по формуле повёрнутого
/// прямоугольника — контент никогда не выходит за границы и не режется.
class _CuvettePair extends StatelessWidget {
  final int turns;
  final bool swapped;
  final Duration duration;
  final Curve curve;
  final Widget Function(double counterAngle) reagentBuilder;
  final Widget Function(double counterAngle) solutionBuilder;

  const _CuvettePair({
    required this.turns,
    required this.swapped,
    required this.duration,
    required this.curve,
    required this.reagentBuilder,
    required this.solutionBuilder,
  });

  static const double circleSize = 120;
  static const double gap = 24;
  static const double captionGap = 8;
  static const double captionHeight = 16;

  static const double baseWidth = circleSize * 2 + gap; // 264
  static const double baseHeight =
      circleSize + captionGap + captionHeight; // 144

  Widget _station(ThemeData theme, Widget circle, String label) {
    return SizedBox(
      width: circleSize,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          circle,
          const SizedBox(height: captionGap),
          SizedBox(
            height: captionHeight,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: theme.textTheme.labelMedium,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // begin == end: TweenAnimationBuilder анимирует и самое первое
    // появление, если begin != end. Сохранённая раскладка должна
    // применяться мгновенно, без «прокрутки» от нуля при входе на экран.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: turns * 0.25, end: turns * 0.25),
      duration: duration,
      curve: curve,
      builder: (context, value, _) {
        final angle = value * 2 * math.pi;
        final counterAngle = -angle;

        // Перестановка: кюветы плавно проезжают сквозь друг друга.
        // begin == end — сохранённая перестановка применяется мгновенно.
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(
            begin: swapped ? 1.0 : 0.0,
            end: swapped ? 1.0 : 0.0,
          ),
          duration: duration,
          curve: curve,
          builder: (context, swapT, _) {
            // Расстояние между центрами кювет: каждая смещается
            // ровно в слот соседа, оставаясь в габаритах пары.
            final shift = (circleSize + gap) * swapT;

            final base = SizedBox(
              width: baseWidth,
              height: baseHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Transform.translate(
                    offset: Offset(shift, 0),
                    child:
                        _station(theme, reagentBuilder(counterAngle), 'Реактив'),
                  ),
                  const SizedBox(width: gap),
                  Transform.translate(
                    offset: Offset(-shift, 0),
                    child:
                        _station(theme, solutionBuilder(counterAngle), 'Вода'),
                  ),
                ],
              ),
            );

            // Габарит повёрнутого прямоугольника — чтобы поворот шёл
            // плавно и без обрезки на промежуточных углах.
            final c = math.cos(angle).abs();
            final s = math.sin(angle).abs();
            final boxWidth = baseWidth * c + baseHeight * s;
            final boxHeight = baseWidth * s + baseHeight * c;

            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: SizedBox(
                width: boxWidth,
                height: boxHeight,
                child: OverflowBox(
                  alignment: Alignment.center,
                  minWidth: baseWidth,
                  maxWidth: baseWidth,
                  minHeight: baseHeight,
                  maxHeight: baseHeight,
                  child: Transform.rotate(angle: angle, child: base),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Кнопка управления парой кювет («Повернуть», «Переставить»).
class _PairActionButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final String tooltip;
  final String semanticsLabel;
  final VoidCallback onTap;

  const _PairActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.semanticsLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(20);

    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Белый круг с чёрным крестом.
/// [crossOpacity] — непрозрачность креста,
/// [contentAngle] — компенсация поворота пары, чтобы крест оставался прямым.
class _CrossedWhiteCircle extends StatelessWidget {
  final double radius;
  final double crossOpacity;
  final double contentAngle;

  const _CrossedWhiteCircle({
    required this.radius,
    this.crossOpacity = 1.0,
    this.contentAngle = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.black12, width: 1),
      ),
      child: Transform.rotate(
        angle: contentAngle,
        child: CustomPaint(
          painter: _CrossPainter(opacity: crossOpacity),
        ),
      ),
    );
  }
}

class _CrossPainter extends CustomPainter {
  final double opacity;

  const _CrossPainter({required this.opacity});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: opacity.clamp(0.0, 1.0))
      ..strokeWidth = 6.0
      ..style = PaintingStyle.stroke;

    final center = Offset(size.width / 2, size.height / 2);
    final crossSize = size.width * 0.4;

    canvas.drawLine(
      Offset(center.dx - crossSize, center.dy),
      Offset(center.dx + crossSize, center.dy),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - crossSize),
      Offset(center.dx, center.dy + crossSize),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CrossPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}