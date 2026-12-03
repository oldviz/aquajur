import 'package:material_ui/material_ui.dart';
import '../core/catalog.dart';

/// Элемент выпадающего списка с выровненными колонками:
///
/// `КОД   Название`
class TypeDropdownItem extends StatelessWidget {
  final String label;

  /// Фиксированная ширина колонки кода (выровненные колонки списка).
  /// null — код занимает естественную ширину, отступ до названия
  /// примерно в один символ.
  final double? codeWidth;

  const TypeDropdownItem({
    super.key,
    required this.label,
    this.codeWidth = 78,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final parts = Catalog.splitTypeLabel(label);

    if (parts.code.isEmpty && parts.name.isEmpty) {
      return const SizedBox.shrink();
    }

    if (parts.name.isEmpty) {
      return Text(
        parts.code,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    if (parts.code.isEmpty) {
      return Text(
        parts.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final codeText = Text(
      parts.code,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );

    return Row(
      children: [
        if (codeWidth != null)
          SizedBox(width: codeWidth, child: codeText)
        else ...[
          codeText,
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            parts.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}