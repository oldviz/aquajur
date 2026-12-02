// lib/screens/kh_titration_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class KhTitrationScreen extends StatefulWidget {
  final String testName;
  final ValueChanged<double> onResultSelected;

  const KhTitrationScreen({
    super.key,
    required this.testName,
    required this.onResultSelected,
  });

  @override
  State<KhTitrationScreen> createState() => _KhTitrationScreenState();
}

class _KhTitrationScreenState extends State<KhTitrationScreen> {
  final TextEditingController _inputController = TextEditingController();
  double? _calculatedResult;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  void _calculate() {
    final text = _inputController.text.replaceAll(',', '.');
    final value = double.tryParse(text);
    if (value != null && value >= 0) {
      setState(() {
        // Формула для KH: введенное значение * 10
        _calculatedResult = value * 10;
      });
    } else {
      setState(() {
        _calculatedResult = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите корректное число')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(widget.testName)),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // === ИНСТРУКЦИЯ ===
            Expanded(
              flex: 3,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Инструкция по титрованию KH:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 12),
                      Text(
                          '1. Мерным шприцем наберите в кювету ровно 5 мл тестируемой воды.'),
                      const SizedBox(height: 8),
                      Text('2. Добавьте в кювету 3 капли индикатора KH#1.'),
                      const SizedBox(height: 8),
                      Text(
                          '3. Наберите шприц для титрования ровно 1 мл титранта KH#2.'),
                      const SizedBox(height: 8),
                      Text(
                        '4. Добавляйте титрант в тестируемую воду до тех пор, пока цвет жидкости не изменится с зелёного (цвет 1) на коричневый (цвет 2). Красный цвет (3) означает избыток титранта.',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary),
                      ),
                      const SizedBox(height: 8),
                      Text(
                          '5. Определите по шприцу количество израсходованного титранта в миллилитрах. Введите это значение ниже.'),
                      const SizedBox(height: 16),
                      // Визуальная подсказка цветов для KH
                      Center(
                        child: Container(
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
                              Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.green[600])),
                                    const SizedBox(height: 4),
                                    Text('1',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold))
                                  ]),
                              Icon(Icons.arrow_forward,
                                  color: theme.colorScheme.outline),
                              Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.brown[700])),
                                    const SizedBox(height: 4),
                                    Text('2',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold))
                                  ]),
                              Icon(Icons.arrow_forward,
                                  color: theme.colorScheme.outline),
                              Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.red[700])),
                                    const SizedBox(height: 4),
                                    Text('3',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold))
                                  ]),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // === ПОЛЕ ВВОДА И РАСЧЕТ ===
            Expanded(
              flex: 2,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextField(
                      controller: _inputController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Израсходовано титранта (мл)',
                        hintText: 'Например: 0.5',
                        border: OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(Icons.calculate),
                          onPressed: _calculate,
                          tooltip: 'Рассчитать',
                        ),
                      ),
                      onSubmitted: (_) => _calculate(),
                    ),
                    const SizedBox(height: 24),

                    // Результат расчета
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: theme.colorScheme.primary),
                        borderRadius: BorderRadius.circular(8),
                        color:
                            theme.colorScheme.primary.withValues(alpha: 0.1),
                      ),
                      child: Text(
                        _calculatedResult != null
                            ? '${_calculatedResult!.toStringAsFixed(1)} °dKH'
                            : '--- °dKH',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Кнопка ГОТОВО
                    ElevatedButton.icon(
                      onPressed: _calculatedResult != null
                          ? () {
                              Navigator.pop(context, _calculatedResult);
                            }
                          : null,
                      icon: Icon(Icons.check),
                      label: Text('ГОТОВО'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: Size(double.infinity, 50),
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