import 'package:material_ui/material_ui.dart';

/// Вспомогательный виджет для отображения кода типа (pH, NO2) в левой колонке
class EventCodeLabel extends StatelessWidget {
  final String text;
  const EventCodeLabel({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 56,
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }
}

class CompactEventTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String value;
  final TextStyle? valueStyle;

  /// Произвольный виджет в слоте значения (например, пиктограмма
  /// причины + число). Если задан, заменяет текстовое [value].
  final Widget? valueWidget;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// Сколько строк занимает заголовок.
  /// 1 (по умолчанию) — одна строка с многоточием, как в списках тестов.
  /// null — без ограничения: текст показывается целиком (заметки).
  final int? titleMaxLines;

  /// Колбэк для фильтра «Динамика» (если null — пункт не показывается)
  final VoidCallback? onSortByType;
  final String? sortLabel;

  /// Колбэк для пункта «График» (если null — пункт не показывается)
  final VoidCallback? onShowChart;
  final String? chartLabel;

  const CompactEventTile({
    super.key,
    this.leading,
    required this.title,
    this.value = '',
    this.valueStyle,
    this.valueWidget,
    required this.onEdit,
    required this.onDelete,
    this.titleMaxLines = 1,
    this.onSortByType,
    this.sortLabel,
    this.onShowChart,
    this.chartLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bool multiline = titleMaxLines == null || titleMaxLines! > 1;

    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      minLeadingWidth: 0,
      leading: leading,
      title: Text(
        title,
        maxLines: titleMaxLines,
        overflow:
            titleMaxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          height: multiline ? 1.35 : null,
          color: colorScheme.onSurface,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (valueWidget != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: valueWidget,
            )
          else if (value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 100),
                child: Text(
                  value,
                  maxLines: 2,
                  textAlign: TextAlign.right,
                  style: valueStyle ??
                      TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.secondary,
                      ),
                ),
              ),
            ),
        ],
      ),
      onLongPress: () => _showCenteredActions(context),
    );
  }

  void _showCenteredActions(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final hasVisualization = onShowChart != null || onSortByType != null;
        return Center(
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            color: colorScheme.surface,
            child: SizedBox(
              width: 240,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onShowChart != null)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.show_chart,
                          size: 20, color: colorScheme.primary),
                      title: Text(
                        chartLabel ?? 'График',
                        style: TextStyle(
                            fontSize: 15, color: colorScheme.primary),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        onShowChart!();
                      },
                    ),
                  if (onSortByType != null)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.timeline_outlined,
                          size: 20, color: colorScheme.primary),
                      title: Text(
                        sortLabel ?? 'Динамика',
                        style: TextStyle(
                            fontSize: 15, color: colorScheme.primary),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        onSortByType!();
                      },
                    ),
                  if (hasVisualization)
                    Container(
                      height: 1,
                      color: colorScheme.outlineVariant,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.edit_outlined,
                        size: 20, color: colorScheme.onSurfaceVariant),
                    title: Text('Изменить',
                        style: TextStyle(
                            fontSize: 15, color: colorScheme.onSurface)),
                    onTap: () {
                      Navigator.pop(ctx);
                      onEdit();
                    },
                  ),
                  Container(
                    height: 1,
                    color: colorScheme.outlineVariant,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.delete_outline,
                        color: Colors.redAccent, size: 20),
                    title: const Text('Удалить',
                        style:
                            TextStyle(color: Colors.redAccent, fontSize: 15)),
                    onTap: () {
                      Navigator.pop(ctx);
                      onDelete();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}