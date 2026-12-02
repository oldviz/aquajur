import 'package:flutter/services.dart';

/// Форматтер для ввода чисел с плавающей точкой или целых.
///
/// Правила:
/// 1. Разрешены только цифры, точка и запятая.
/// 2. Запятая всегда заменяется на точку.
/// 3. Оставляется только первая точка (дробный разделитель).
/// 4. Если [allowDecimal] == false, точка/запятая игнорируются.
///
/// Ведущие нули НЕ удаляются на лету — они корректно отбрасываются
/// при парсинге значения во время сохранения (int.tryParse / parseDouble).
class SmartNumberFormatter extends TextInputFormatter {
  final bool allowDecimal;
  const SmartNumberFormatter({this.allowDecimal = true});

  static bool _isDigit(String ch) {
    if (ch.length != 1) return false;
    final c = ch.codeUnitAt(0);
    return c >= 0x30 && c <= 0x39; // '0'..'9'
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue;
    }

    // Замена запятой на точку не меняет длину, поэтому индекс курсора тот же.
    final String s = newValue.text.replaceAll(',', '.');
    final int caretInS = newValue.selection.baseOffset;

    // Фильтрация допустимых символов + только первая точка.
    // Одновременно строим карту: сколько «выживших» символов стоит
    // перед каждой исходной позицией — это даёт корректный курсор.
    final StringBuffer out = StringBuffer();
    final List<int> map = List<int>.filled(s.length + 1, 0);
    bool seenDot = false;

    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      bool keep;
      if (_isDigit(ch)) {
        keep = true;
      } else if (allowDecimal && ch == '.') {
        if (seenDot) {
          keep = false;
        } else {
          seenDot = true;
          keep = true;
        }
      } else {
        keep = false;
      }
      if (keep) out.write(ch);
      map[i + 1] = out.length;
    }

    final String t = out.toString();
    int caret = (caretInS >= 0 && caretInS <= s.length)
        ? map[caretInS]
        : t.length;
    if (caret > t.length) caret = t.length;

    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: caret),
    );
  }
}