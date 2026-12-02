import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'type_label.dart';

class WizardTypeOption {
  final String id;
  final String label;
  final Widget? leading;
  final bool plainText;

  const WizardTypeOption({
    required this.id,
    required this.label,
    this.leading,
    this.plainText = false,
  });
}

class WizardTypeStep extends StatelessWidget {
  final String title;
  final bool loading;
  final List<WizardTypeOption> options;
  final String emptyMessage;
  final bool allowCreateNew;
  final VoidCallback? onCreateNew;
  final VoidCallback? onOpenManager; // <--- ВОЗВРАЩЕН ПАРАМЕТР
  final ValueChanged<WizardTypeOption> onSelect;
  final VoidCallback? onClose;

  const WizardTypeStep({
    super.key,
    required this.title,
    required this.options,
    required this.onSelect,
    this.loading = false,
    this.emptyMessage = 'Список пуст',
    this.allowCreateNew = false,
    this.onCreateNew,
    this.onOpenManager, // <--- ВОЗВРАЩЕН ПАРАМЕТР
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final closeAction = onClose ?? () => Navigator.of(context).pop();
    final colorScheme = Theme.of(context).colorScheme;

    final header = Padding(
      padding: const EdgeInsets.only(left: 8, right: 4, bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          IconButton(
            onPressed: closeAction,
            tooltip: 'Закрыть',
            icon: Icon(
              Icons.close,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    if (loading) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: CircularProgressIndicator(),
            ),
          ),
        ],
      );
    }

    // Расчет количества элементов: опции + (кнопка создания) + (кнопка менеджера)
    int extraItems = 0;
    if (allowCreateNew) extraItems++;
    if (onOpenManager != null) extraItems++;

    final itemCount = options.length + extraItems;

    if (itemCount == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                emptyMessage,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      );
    }

    final maxListHeight = math.min(
      720.0,
      MediaQuery.of(context).size.height * 0.65,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxListHeight,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const ClampingScrollPhysics(),
            itemCount: itemCount,
            itemBuilder: (context, index) {
              // 1. Обычные опции
              if (index < options.length) {
                final option = options[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: const VisualDensity(vertical: -4),
                  leading: option.leading,
                  title: _buildTitle(option, colorScheme),
                  trailing: Icon(
                    Icons.chevron_right,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => onSelect(option),
                );
              }

              // Определяем индексы специальных кнопок
              final createButtonIndex = options.length;
              final managerButtonIndex = options.length + (allowCreateNew ? 1 : 0);

              // 2. Кнопка "Новый тип..."
              if (allowCreateNew && index == createButtonIndex) {
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: const VisualDensity(vertical: -4),
                  title: Text(
                    '＋ Новый тип…',
                    style: TextStyle(color: colorScheme.primary),
                  ),
                  trailing: Icon(
                    Icons.add,
                    color: colorScheme.primary,
                  ),
                  onTap: onCreateNew,
                );
              }

              // 3. Кнопка "Менеджер тестов"
              if (onOpenManager != null && index == managerButtonIndex) {
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: const VisualDensity(vertical: -4),
                  leading: Icon(Icons.tune, size: 20, color: colorScheme.onSurfaceVariant),
                  title: Text(
                    'Менеджер тестов',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  trailing: Icon(
                    Icons.arrow_forward_ios,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onTap: onOpenManager,
                );
              }

              return null;
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTitle(WizardTypeOption option, ColorScheme colorScheme) {
    if (option.plainText || option.leading != null) {
      return Text(
        option.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 15,
        ),
      );
    }
    return TypeDropdownItem(label: option.label);
  }
}