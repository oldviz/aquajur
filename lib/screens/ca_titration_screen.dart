// lib/screens/ca_titration_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/uhe_instructions.dart';
import '../widgets/form_helpers.dart';

enum _CaWaterMode { fresh, sea }

/// Экран титрования кальция.
/// Пресная вода: проба 10 мл, Ca = V × 143.
/// Морская вода: проба 5 мл, Ca = V × 800.
class CaTitrationScreen extends StatefulWidget {
  final String testName;

  const CaTitrationScreen({super.key, required this.testName});

  @override
  State<CaTitrationScreen> createState() => _CaTitrationScreenState();
}

class _CaTitrationScreenState extends State<CaTitrationScreen> {
  static const _prefsKey = 'uhe_ca_water_mode';

  final TextEditingController _titrant = TextEditingController();
  _CaWaterMode _mode = _CaWaterMode.fresh;
  double? _result;

  @override
  void initState() {
    super.initState();
    _titrant.addListener(_recalculate);
    _loadMode();
  }

  @override
  void dispose() {
    _titrant.removeListener(_recalculate);
    _titrant.dispose();
    super.dispose();
  }

  Future<void> _loadMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_prefsKey);
      if (!mounted || stored == null) return;
      setState(() {
        _mode = stored == 'sea' ? _CaWaterMode.sea : _CaWaterMode.fresh;
        _result = _compute();
      });
    } catch (_) {
      // Настройка не критична — остаётся значение по умолчанию.
    }
  }

  Future<void> _setMode(_CaWaterMode mode) async {
    setState(() {
      _mode = mode;
      _result = _compute();
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        mode == _CaWaterMode.sea ? 'sea' : 'fresh',
      );
    } catch (_) {}
  }

  double get _factor => _mode == _CaWaterMode.fresh ? 143.0 : 800.0;

  String get _sampleVolume => _mode == _CaWaterMode.fresh ? '10 мл' : '5 мл';

  String get _instruction => _mode == _CaWaterMode.fresh
      ? UheInstructions.caFresh
      : UheInstructions.caSea;

  double? _compute() {
    final v = double.tryParse(_titrant.text.trim().replaceAll(',', '.'));
    if (v == null || v < 0) return null;
    return v * _factor;
  }

  void _recalculate() {
    if (!mounted) return;
    setState(() => _result = _compute());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.testName)),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_CaWaterMode>(
              segments: const [
                ButtonSegment(
                  value: _CaWaterMode.fresh,
                  label: Text('Пресная'),
                ),
                ButtonSegment(
                  value: _CaWaterMode.sea,
                  label: Text('Морская'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => _setMode(s.first),
            ),
            const SizedBox(height: 4),
            Text(
              'Проба $_sampleVolume • множитель ×${_factor.toStringAsFixed(0)}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),

            // === ИНСТРУКЦИЯ ===
            Expanded(
              flex: 3,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        _instruction,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const _TitrationColorHint(),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // === ВВОД И РЕЗУЛЬТАТ ===
            Expanded(
              flex: 2,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NumberFormField(
                      controller: _titrant,
                      label: 'Израсходовано титранта (мл)',
                      helperText: 'Например: 0.5',
                      decimal: true,
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: cs.primary),
                        borderRadius: BorderRadius.circular(8),
                        color: cs.primary.withValues(alpha: 0.08),
                      ),
                      child: Text(
                        _result != null
                            ? '${_result!.toStringAsFixed(0)} мг/л'
                            : '— мг/л',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _result == null
                          ? null
                          : () => Navigator.pop(context, _result),
                      icon: const Icon(Icons.check),
                      label: const Text('ГОТОВО'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Подсказка смены цвета при титровании: красный → фиолетовый → синий.
class _TitrationColorHint extends StatelessWidget {
  const _TitrationColorHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 80,
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
        color: Colors.white.withValues(alpha: 0.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _dot(Colors.red.shade700, '1'),
          Icon(Icons.arrow_forward, color: theme.colorScheme.outline),
          _dot(Colors.purple.shade700, '2'),
          Icon(Icons.arrow_forward, color: theme.colorScheme.outline),
          _dot(Colors.blue.shade700, '3'),
        ],
      ),
    );
  }

  Widget _dot(Color color, String label) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }
}