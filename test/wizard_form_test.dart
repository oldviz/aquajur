import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/gh_titration_screen.dart';
import 'package:aquarium_journal/screens/tabs/forms/fertilizer_form.dart';
import 'package:aquarium_journal/screens/tabs/forms/maintenance_form.dart';
import 'package:aquarium_journal/screens/tabs/forms/note_form.dart';
import 'package:aquarium_journal/screens/tabs/forms/test_form.dart';
import 'package:aquarium_journal/services/test_visibility_service.dart';
import 'package:aquarium_journal/widgets/form_helpers.dart';
import 'package:aquarium_journal/widgets/wizard_form_sheet.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('шаг выбора типа остаётся нижней шторкой', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<void>(
              context,
              (_, __) => const SizedBox(
                key: Key('panel'),
                height: 200,
                child: Center(child: Text('форма')),
              ),
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    // Панель прижата к низу экрана, как обычная шторка.
    expect(
      tester.getBottomLeft(find.byKey(const Key('panel'))).dy,
      moreOrLessEquals(800, epsilon: 1),
    );

    // Тап мимо окна закрывает шторку.
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(find.text('форма'), findsNothing);
  });

  testWidgets('шаг деталей над клавиатурой и не смещается при её появлении',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<void>(
              context,
              (_, wizard) {
                // Как TestForm на шаге деталей: клавиатура ожидается сразу.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  wizard.expectKeyboard(true);
                });
                return const SizedBox(
                  key: Key('panel'),
                  height: 200,
                  child: Center(child: Text('форма')),
                );
              },
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    // Область клавиатуры (подсказка 300) зарезервирована сразу:
    // низ окна на 800 - 300 - 16 (зазор) = 484; содержимое (ключ 'panel')
    // выше на внутренний отступ панели 16 + бордер 3 -> 465.
    final bottom = tester.getBottomLeft(find.byKey(const Key('panel'))).dy;
    expect(bottom, moreOrLessEquals(465, epsilon: 1));

    // Клавиатура выезжает на зарезервированную высоту — окно на месте.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.byKey(const Key('panel'))).dy,
      moreOrLessEquals(bottom, epsilon: 1),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester.getBottomLeft(find.byKey(const Key('panel'))).dy,
      moreOrLessEquals(bottom, epsilon: 1),
    );

    // Тап мимо центрированного окна тоже закрывает его.
    await tester.tapAt(const Offset(200, 50));
    await tester.pumpAndSettle();
    expect(find.text('форма'), findsNothing);
  });

  testWidgets('сохранённая высота клавиатуры резервируется сразу после перезапуска',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    // Имитация перезапуска: высота клавиатуры известна из prefs.
    SharedPreferences.setMockInitialValues({'wizard_keyboard_bottom': 350.0});

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<void>(
              context,
              (_, wizard) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  wizard.expectKeyboard(true);
                });
                return const SizedBox(
                  key: Key('panel'),
                  height: 200,
                  child: Center(child: Text('форма')),
                );
              },
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    // Резерв 350 с первого кадра: низ окна 800 - 350 - 16 = 434;
    // содержимое выше на внутренний отступ панели 16 + бордер 3 -> 415.
    final bottom = tester.getBottomLeft(find.byKey(const Key('panel'))).dy;
    expect(bottom, moreOrLessEquals(415, epsilon: 1));

    // Реальная клавиатура той же высоты — окно не дёргается.
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.byKey(const Key('panel'))).dy,
      moreOrLessEquals(bottom, epsilon: 1),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.getBottomLeft(find.byKey(const Key('panel'))).dy,
      moreOrLessEquals(bottom, epsilon: 1),
    );
  });

  testWidgets('выбор типа открывает шаг деталей, а не сбрасывает список',
      (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final visibility = TestVisibilityService();
    addTearDown(visibility.dispose);

    final aquariumId = await db.createAquarium(
      name: 'Тестовый',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );
    final typeId = await db.addTestType('GH: Общая жёсткость');
    await visibility.setVisible(typeId, true);

    await tester.pumpWidget(
      ChangeNotifierProvider<TestVisibilityService>.value(
        value: visibility,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showWizardFormSheet<DateTime?>(
                  context,
                  (_, wizard) => TestForm(
                    db: db,
                    aquariumId: aquariumId,
                    wizard: wizard,
                  ),
                  centerDetails: true,
                ),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    // Шаг выбора типа.
    expect(find.text('Выберите тип теста'), findsOneWidget);

    // Выбор типа переводит на шаг деталей (форма не перемонтируется).
    await tester.tap(find.text('Общая жёсткость'));
    await tester.pumpAndSettle();

    expect(find.text('Результат'), findsOneWidget);
    expect(find.text('Выберите тип теста'), findsNothing);

    // Возврат карандашом: список снова внизу, без падения сверху.
    await tester.tap(find.byTooltip('Изменить тип'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите тип теста'), findsOneWidget);

    // Повторный выбор: детали сразу на месте, без выпрыгивания снизу.
    await tester.tap(find.text('Общая жёсткость'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Результат'), findsOneWidget);
    final pos1 = tester.getBottomLeft(find.byType(NumberFormField)).dy;
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      tester.getBottomLeft(find.byType(NumberFormField)).dy,
      moreOrLessEquals(pos1, epsilon: 1),
    );
  });

  testWidgets('переход к калькулятору из формы теста скрывает клавиатуру',
      (tester) async {
    // Экран титрования рассчитан на высоту телефона.
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final visibility = TestVisibilityService();
    addTearDown(visibility.dispose);

    final aquariumId = await db.createAquarium(
      name: 'Тестовый',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );
    final typeId = await db.addTestType('GH: Общая жёсткость');

    await tester.pumpWidget(
      ChangeNotifierProvider<TestVisibilityService>.value(
        value: visibility,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showWizardFormSheet<DateTime?>(
                  context,
                  (_, wizard) => TestForm(
                    db: db,
                    aquariumId: aquariumId,
                    presetTypeId: typeId,
                    wizard: wizard,
                  ),
                  centerDetails: true,
                ),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    // Имя типа резолвится стримом drift — нужен реальный async-прогон.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    // Шаг деталей: поле результата в фокусе, клавиатура показана.
    expect(find.text('Результат'), findsOneWidget);
    expect(find.text('Загрузка…'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);

    // Поле результата и калькулятор — в одной строке, кнопки прижаты
    // к правому краю контента (400 - 16 - 16 - 3 = 365), поле занимает
    // всю свободную ширину до кнопки (365 - 48 = 317).
    final fieldCenter = tester.getCenter(find.byType(NumberFormField));
    final tubeCenter = tester.getCenter(find.byTooltip('Калькулятор теста'));
    expect((fieldCenter.dy - tubeCenter.dy).abs(), lessThan(8));
    expect(
      tester.getTopRight(find.byType(IconButton).last).dx,
      moreOrLessEquals(365, epsilon: 1),
    );
    expect(
      tester.getTopRight(find.byType(NumberFormField)).dx,
      moreOrLessEquals(317, epsilon: 1),
    );

    // Нажатие на пробирку открывает калькулятор и убирает клавиатуру.
    await tester.tap(find.byTooltip('Калькулятор теста'));
    await tester.pumpAndSettle();

    expect(find.byType(GhTitrationScreen), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    // Возврат назад: фокус на поле результата восстановлен,
    // клавиатура снова показана.
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    expect(find.byType(GhTitrationScreen), findsNothing);
    expect(find.text('Результат'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    // Круглый крестик на правом верхнем углу закрывает окно.
    // Центр круга — ровно на углу панели, тапаем по внутренней
    // четверти круга.
    final badgeCenter = tester.getCenter(find.byTooltip('Закрыть'));
    await tester.tapAt(badgeCenter - const Offset(8, -8));
    await tester.pumpAndSettle();
    expect(find.byType(NumberFormField), findsNothing);
  });

  testWidgets('форма заметки сразу в режиме деталей с бейджем', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aquariumId = await db.createAquarium(
      name: 'Тестовый',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<DateTime?>(
              context,
              (_, wizard) => NoteForm(
                db: db,
                aquariumId: aquariumId,
                wizard: wizard,
              ),
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    expect(find.text('Заметка'), findsOneWidget);
    expect(find.byTooltip('Закрыть'), findsOneWidget);
    // Панель припаркована над зарезервированной клавиатурой,
    // а не лежит у низа экрана.
    expect(
      tester.getBottomLeft(find.byType(FormDateTimeField)).dy,
      lessThan(500),
    );

    // Тап мимо окна закрывает форму.
    await tester.tapAt(const Offset(200, 50));
    await tester.pumpAndSettle();
    expect(find.text('Заметка'), findsNothing);
  });

  testWidgets('форма удобрения: выбор типа открывает детали с бейджем',
      (tester) async {
    tester.view.physicalSize = const Size(393, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aquariumId = await db.createAquarium(
      name: 'Тестовый',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );
    await db.addFertilizerType('Fe: Железо');

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<DateTime?>(
              context,
              (_, wizard) => FertilizerForm(
                db: db,
                aquariumId: aquariumId,
                aquariumVolume: 100,
                wizard: wizard,
              ),
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Выберите удобрение'), findsOneWidget);

    await tester.tap(find.text('Железо'));
    await tester.pumpAndSettle();

    expect(find.text('Дозировка (мг/л)'), findsOneWidget);
    expect(find.text('Всего'), findsOneWidget);
    expect(find.byTooltip('Закрыть'), findsOneWidget);

    // Оба поля — в одной строке (верхние края совпадают).
    final fields = find.byType(NumberFormField);
    expect(fields, findsNWidgets(2));
    expect(
      tester.getTopLeft(fields.at(0)).dy,
      moreOrLessEquals(tester.getTopLeft(fields.at(1)).dy, epsilon: 1),
    );

    // «Всего» — слева, дозировка — справа; подпись объёма аквариума
    // под левым полем.
    expect(
      tester.getTopLeft(find.text('Всего')).dx,
      lessThan(tester.getTopLeft(find.text('Дозировка (мг/л)')).dx),
    );
    expect(
      tester.getTopLeft(find.text('Объём аквариума: 100 л')).dx,
      lessThan(tester.getTopLeft(find.text('Дозировка (мг/л)')).dx),
    );

    // Кнопки разнесены по строкам: калькулятор — у полей,
    // карандаш — у названия, сохранение — у даты.
    final fieldCenterDy = tester.getCenter(fields.at(0)).dy;
    expect(
      tester.getCenter(find.byTooltip('Калькулятор дозировки')).dy,
      moreOrLessEquals(fieldCenterDy, epsilon: 2),
    );
    expect(
      tester.getCenter(find.byTooltip('Изменить тип')).dy,
      moreOrLessEquals(tester.getCenter(find.text('Железо')).dy, epsilon: 8),
    );
    expect(
      tester.getCenter(find.byTooltip('Сохранить')).dy,
      moreOrLessEquals(
          tester.getCenter(find.byType(FormDateTimeField)).dy, epsilon: 2),
    );

    // Поля «Всего» и «Дозировка» — одинаковой ширины (1:1).
    expect(
      tester.getSize(fields.at(0)).width,
      moreOrLessEquals(tester.getSize(fields.at(1)).width, epsilon: 1),
    );

    // Фокус после входа в детали — на поле «Всего» (первое поле).
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).focusNode?.hasFocus,
      isTrue,
    );
  });

  testWidgets('обслуживание: подмена с полем, сифонка без поля, кнопки в строке',
      (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final aquariumId = await db.createAquarium(
      name: 'Тестовый',
      volume: 100,
      l: 80,
      w: 35,
      h: 45,
      glassThicknessMm: 8,
      airGapCm: 2,
      substrateHeightCm: 5,
      substrateDisplacementFactor: 0.65,
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showWizardFormSheet<DateTime?>(
              context,
              (_, wizard) => MaintenanceForm(
                db: db,
                aquariumId: aquariumId,
                wizard: wizard,
              ),
              centerDetails: true,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите тип обслуживания'), findsOneWidget);

    // Подмена: поле на всю ширину; сохранение — в строке с датой,
    // карандаш — в строке с названием.
    await tester.tap(find.text('Подмена'));
    await tester.pumpAndSettle();
    expect(find.text('Объём подмены (л)'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('Сохранить')).dy,
      moreOrLessEquals(
          tester.getCenter(find.byType(FormDateTimeField)).dy, epsilon: 2),
    );
    expect(
      tester.getCenter(find.byTooltip('Изменить тип')).dy,
      moreOrLessEquals(tester.getCenter(find.text('Подмена')).dy, epsilon: 8),
    );
    // Поле подмены — той же ширины, что и поле даты.
    expect(
      tester.getSize(find.byType(NumberFormField)).width,
      moreOrLessEquals(
          tester.getSize(find.byType(FormDateTimeField)).width, epsilon: 1),
    );

    // Карандаш → список → сифонка: та же строка, но без поля ввода.
    await tester.tap(find.byTooltip('Изменить тип'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сифонка грунта'));
    await tester.pumpAndSettle();

    expect(find.byType(NumberFormField), findsNothing);
    expect(find.byTooltip('Сохранить'), findsOneWidget);
    expect(find.text('Сифонка грунта'), findsOneWidget);
  });
}