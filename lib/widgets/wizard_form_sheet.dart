// lib/widgets/wizard_form_sheet.dart
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Контроллер пошаговой формы.
class WizardFormController {
  final ValueNotifier<bool> keyboardExpected = ValueNotifier<bool>(false);

  void expectKeyboard(bool value) {
    keyboardExpected.value = value;
  }

  void dispose() {
    keyboardExpected.dispose();
  }
}

/// Показывает форму wizard как диалог, центрированный по вертикали.
/// В отличие от нижней шторки, окно не зависит от клавиатуры:
/// не «лежит» на ней и не дёргается при её появлении.
/// Возвращает результат T?, если форма была закрыта через Navigator.pop(result).
Future<T?> showWizardFormDialog<T>(
  BuildContext ctx,
  Widget Function(BuildContext context, WizardFormController wizard) builder,
) async {
  final controller = WizardFormController();
  try {
    return await showDialog<T>(
      context: ctx,
      barrierDismissible: true,
      builder: (context) {
        final mq = MediaQuery.of(context);
        return Dialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: mq.size.height -
                  mq.viewPadding.top -
                  mq.viewPadding.bottom -
                  32,
            ),
            child: builder(context, controller),
          ),
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

/// Показывает пошаговую нижнюю шторку.
/// Возвращает результат T?, если форма была закрыта с помощью Navigator.pop(result).
Future<T?> showWizardFormSheet<T>(
  BuildContext ctx,
  Widget Function(BuildContext context, WizardFormController wizard) builder,
) async {
  final controller = WizardFormController();
  try {
    return await showModalBottomSheet<T>(
      context: ctx,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WizardFormContainer(
        controller: controller,
        child: builder(context, controller),
      ),
    );
  } finally {
    controller.dispose();
  }
}

class _WizardFormContainer extends StatefulWidget {
  static double _rememberedKeyboardBottom = 0;

  final WizardFormController controller;
  final Widget child;

  const _WizardFormContainer({
    required this.controller,
    required this.child,
  });

  @override
  State<_WizardFormContainer> createState() => _WizardFormContainerState();
}

class _WizardFormContainerState extends State<_WizardFormContainer> {
  double _maxKeyboardBottom = 0;

  @override
  void initState() {
    super.initState();
    _maxKeyboardBottom = _WizardFormContainer._rememberedKeyboardBottom;
    widget.controller.keyboardExpected.addListener(_onExpectedChanged);
  }

  @override
  void dispose() {
    widget.controller.keyboardExpected.removeListener(_onExpectedChanged);
    super.dispose();
  }

  void _onExpectedChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final currentKeyboardBottom = mq.viewInsets.bottom;
    final systemBottom = mq.viewPadding.bottom;

    if (currentKeyboardBottom > _maxKeyboardBottom) {
      _maxKeyboardBottom = currentKeyboardBottom;
      _WizardFormContainer._rememberedKeyboardBottom = currentKeyboardBottom;
    }

    final expectedKeyboard = widget.controller.keyboardExpected.value;

    double targetBottom;
    if (expectedKeyboard) {
      final hint = _maxKeyboardBottom > 0 ? _maxKeyboardBottom : 300.0;
      targetBottom = math.max(
        systemBottom,
        math.max(currentKeyboardBottom, hint),
      );
    } else {
      targetBottom = math.max(systemBottom, currentKeyboardBottom);
    }

    final availableHeight = math.max(
      220.0,
      mq.size.height - mq.viewPadding.top - targetBottom - 32,
    );

    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.fromLTRB(16, 16, 16, targetBottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: availableHeight,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(16),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}