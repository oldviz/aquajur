// lib/widgets/wizard_form_sheet.dart
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const _keyboardPrefsKey = 'wizard_keyboard_bottom';

/// Загружает сохранённую высоту клавиатуры до показа шторки, чтобы
/// область клавиатуры резервировалась точно уже в первом кадре
/// (в т.ч. после перезапуска приложения).
Future<void> _preloadRememberedKeyboard() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getDouble(_keyboardPrefsKey) ?? 0;
    if (stored > _WizardFormContainer._rememberedKeyboardBottom) {
      _WizardFormContainer._rememberedKeyboardBottom = stored;
    }
  } catch (_) {
    // Не критично — останется подсказка по умолчанию.
  }
}

Future<void> _persistKeyboardBottom(double value) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyboardPrefsKey, value);
  } catch (_) {
    // Не критично — в следующий раз высота уточнится снова.
  }
}

/// Показывает пошаговую нижнюю шторку.
/// Возвращает результат T?, если форма была закрыта с помощью Navigator.pop(result).
///
/// [centerDetails] — режим формы теста: пока форма ожидает клавиатуру
/// (шаг деталей после выбора типа), окно встаёт над клавиатурой
/// с небольшим зазором, а не прижимается к низу экрана. Область
/// клавиатуры резервируется заранее, поэтому окно не смещается
/// при её выезде.
Future<T?> showWizardFormSheet<T>(
  BuildContext ctx,
  Widget Function(BuildContext context, WizardFormController wizard) builder, {
  bool centerDetails = false,
}) async {
  await _preloadRememberedKeyboard();
  if (!ctx.mounted) return null;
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
        centerDetails: centerDetails,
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
  final bool centerDetails;
  final Widget child;

  const _WizardFormContainer({
    required this.controller,
    required this.centerDetails,
    required this.child,
  });

  @override
  State<_WizardFormContainer> createState() => _WizardFormContainerState();
}

class _WizardFormContainerState extends State<_WizardFormContainer>
    with SingleTickerProviderStateMixin {
  double _maxKeyboardBottom = 0;

  /// Первое центрирование применяется мгновенно: окно должно сразу
  /// встать на итоговое место, без догоняющего сдвига после появления.
  bool _everCentered = false;

  /// Въезд списка типов снизу при возврате карандашом — как при
  /// первом открытии шторки, а не падение сверху вслед за клавиатурой.
  late final AnimationController _entrance = AnimationController(
    duration: const Duration(milliseconds: 250),
    vsync: this,
  )..value = 1.0;

  bool? _wasCentered;

  @override
  void initState() {
    super.initState();
    _maxKeyboardBottom = _WizardFormContainer._rememberedKeyboardBottom;
    widget.controller.keyboardExpected.addListener(_onExpectedChanged);
  }

  @override
  void dispose() {
    _entrance.dispose();
    widget.controller.keyboardExpected.removeListener(_onExpectedChanged);
    super.dispose();
  }

  void _onExpectedChanged() {
    if (!mounted) return;
    // expectKeyboard вызывается и из initState формы, который может
    // монтироваться во время перестроения дерева (маршрут шторки строит
    // ребёнка через AnimatedBuilder). Синхронный setState в этот момент
    // запрещён — откладываем до конца кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {});
      }
    });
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
      _persistKeyboardBottom(currentKeyboardBottom);
    }

    final expectedKeyboard = widget.controller.keyboardExpected.value;
    final centered = widget.centerDetails && expectedKeyboard;
    final instantCenter = centered && !_everCentered;
    if (centered) _everCentered = true;

    // Смена шага: список типов въезжает снизу, детали встают
    // на место мгновенно — при каждом переключении, не только первом.
    final stepChanged = _wasCentered != null && _wasCentered != centered;
    if (stepChanged) {
      if (centered) {
        _entrance.value = 1.0;
      } else {
        _entrance.forward(from: 0);
      }
    }
    _wasCentered = centered;

    double targetBottom;
    if (expectedKeyboard) {
      final hint = _maxKeyboardBottom > 0 ? _maxKeyboardBottom : 300.0;
      targetBottom = math.max(
        systemBottom,
        math.max(currentKeyboardBottom, hint),
      );
    } else {
      // Во время въезда списка не следуем за скрывающейся клавиатурой,
      // иначе список «спрыгивает» сверху вниз.
      final keyboard = _entrance.isAnimating ? 0.0 : currentKeyboardBottom;
      targetBottom = math.max(systemBottom, keyboard);
    }

    // На шаге деталей панель стоит над клавиатурой с зазором,
    // равным боковым и верхнему отступам окна (16), а не по центру
    // свободной зоны — так окно ниже и ближе к полю ввода.
    final bottomPadding = centered ? targetBottom + 16 : targetBottom;

    // Верхняя граница окна — ниже статус-бара (часы, заряд и т.п.),
    // иначе высокая форма перекрывает его. +12 — зазор, чтобы и
    // выступающий крестик закрытия не попадал в статус-бар.
    final topInset = math.max(16.0, mq.viewPadding.top + 12);

    final availableHeight = math.max(
      220.0,
      mq.size.height - topInset - bottomPadding - 16,
    );

    final borderColor = Color.lerp(
      colorScheme.surface,
      Colors.black,
      0.3,
    )!;

    final panelBox = Container(
      // В режиме деталей — одинаковый внутренний отступ со всех
      // сторон, скругление как у полей ввода и тонкий бордер
      // чуть темнее фона панели.
      padding: centered ? const EdgeInsets.all(16) : null,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: centered
            ? BorderRadius.circular(8)
            : const BorderRadius.vertical(top: Radius.circular(16)),
        border: centered
            ? Border.all(color: borderColor, width: 2)
            : null,
      ),
      // Прозрачный Material между цветной панелью и содержимым:
      // иначе ink-сплески ListTile рисуются под фоном панели
      // и не видны (в debug — ещё и assertion).
      child: Material(
        type: MaterialType.transparency,
        child: widget.child,
      ),
    );

    // Крестик закрытия — круглая накладка у правого верхнего угла
    // панели, смещена на 6 px внутрь (вниз и влево) от угла.
    // Внешняя часть круга попадает в фоновую область, тап по которой
    // тоже закрывает окно.
    //
    // Stack используется всегда, а не только в режиме деталей:
    // смена структуры дерева (Container ↔ Stack) перемонтировала бы
    // форму, и выбор типа сбрасывался бы обратно на шаг списка.
    final panel = Stack(
      clipBehavior: Clip.none,
      children: [
        panelBox,
        if (centered)
          Positioned(
            top: -10,
            right: -10,
            child: Tooltip(
              message: 'Закрыть',
              child: Material(
                color: colorScheme.surface,
                shape: CircleBorder(
                  side: BorderSide(color: borderColor, width: 2),
                ),
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(
                      Icons.close,
                      size: 20,
                      color: Color.lerp(
                        colorScheme.onSurfaceVariant,
                        colorScheme.surface,
                        0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    // Въезд списка типов снизу (при возврате карандашом): панель
    // смещается вниз на высоту экрана и поднимается на место.
    final slidingPanel = AnimatedBuilder(
      animation: _entrance,
      child: panel,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, (1 - _entrance.value) * mq.size.height),
        child: child,
      ),
    );

    // Бокс полной высоты: маршрут шторки прижимает его к низу экрана,
    // а панель внутри прижата к низу области над зарезервированной
    // клавиатурой. Область клавиатуры зарезервирована заранее
    // (сохранённая высота или подсказка), поэтому окно не едет вверх
    // при выезде клавиатуры.
    //
    // Фоновый GestureDetector возвращает закрытие тапом мимо окна:
    // прозрачный Material шторки растянут на весь экран и поглощает
    // тапы, не пуская их к барьеру маршрута.
    return SizedBox(
      height: mq.size.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
          Positioned.fill(
            child: AnimatedPadding(
              duration: instantCenter || stepChanged
                  ? Duration.zero
                  : centered
                      ? const Duration(milliseconds: 220)
                      : const Duration(milliseconds: 120),
              curve: centered ? Curves.easeInOutCubic : Curves.easeOut,
              padding: EdgeInsets.fromLTRB(16, topInset, 16, bottomPadding),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: availableHeight,
                    maxWidth: centered ? 480 : double.infinity,
                  ),
                  child: SizedBox(width: double.infinity, child: slidingPanel),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}