// lib/screens/mg_titration_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/uhe_engine.dart';
import '../services/uhe_instructions.dart';
import '../widgets/form_helpers.dart';

/// Экран титрования магния — ТОЛЬКО для морской воды.
/// Формула оригинала UHE: Mg = (V × 200 − Ca / 20) × 12.2,
/// поэтому значение кальция обязательно.
class MgTitrationScreen extends StatefulWidget {
  final AppDatabase db;
  final String aquariumId;
  final String testName;

  const MgTitrationScreen({
    super.key,
    required this.db,
    required this.aquariumId,
    required this.testName,
  });

  @override
  State<MgTitrationScreen> createState() => _MgTitrationScreenState();
}

class _MgTitrationScreenState extends State<MgTitrationScreen> {
  final TextEditingController _ca = TextEditingController();
  final TextEditingController _titrant = TextEditingController();

  double? _result;
  String? _caHint;

  @override
  void initState() {
    super.initState();
    _ca.addListener(_recalculate);
    _titrant.addListener(_recalculate);
    _loadLastCa();
  }

  @override
  void dispose() {
    _ca.removeListener(_recalculate);
    _titrant.removeListener(_recalculate);
    _ca.dispose();
    _titrant.dispose();
    super.dispose();
  }

  /// Подставляем кальций из последнего сделанного теста Ca этого аквариума.
  Future<void> _loadLastCa() async {
    try {
      final items = await widget.db.watchTests(widget.aquariumId).first;
      for (final item in items) {
        if (UheEngine.resolveKey(item.typeName) != 'CA') continue;
        final v = double.tryParse(item.test.value.trim().replaceAll(',', '.'));
        if (v == null || v <= 0) continue;
        if (!mounted) return;
        _ca.text = _fmtNum(v);
        setState(() {
          _caHint = 'Подставлено из теста Ca от ${_fmtDate(item.test.testDate)}';
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _caHint = 'Тест Ca не найден — введите значение вручную';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _caHint = 'Не удалось прочитать тест Ca — введите значение вручную';
      });
    }
  }

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static String _fmtDate(DateTime d) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}.${d.year}';
  }

  double? _parse(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  double? _compute() {
    final ca = _parse(_ca);
    final v = _parse(_titrant);
    if (ca == null || ca <= 0 || v == null || v < 0) return null;
    final mg = (v * 200.0 - ca / 20.0) * 12.2;
    if (mg <= 0) return null;
    return mg;
  }

  void _recalculate() {
    if (!mounted) return;
    setState(() => _result = _compute());
  }

  /// Пояснение, почему результата нет (когда данные уже введены).
  String? get _problem {
    final ca = _parse(_ca);
    final v = _parse(_titrant);
    if (ca == null || ca <= 0) {
      return 'Нужен результат теста кальция — без него магний не считается.';
    }
    if (v == null || v < 0) return null;
    final mg = (v * 200.0 - ca / 20.0) * 12.2;
    if (mg <= 0) {
      return 'Расчёт даёт результат ≤ 0 — проверьте объём титранта и значение Ca.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final problem = _problem;

    return Scaffold(
      appBar: AppBar(title: Text(widget.testName)),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Только морская вода. Проба 1 мл + 10 мл осмоса. '
                'Магний считается по значению кальция.',
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSecondaryContainer,
                ),
              ),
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
                        UheInstructions.mgSea,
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
                      controller: _ca,
                      label: 'Кальций Ca (мг/л)',
                      helperText: _caHint,
                      decimal: true,
                    ),
                    const SizedBox(height: 12),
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
                    if (problem != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        problem,
                        style: TextStyle(fontSize: 12, color: cs.error),
                      ),
                    ],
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