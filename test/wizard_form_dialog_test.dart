import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/gh_titration_screen.dart';
import 'package:aquarium_journal/screens/tabs/forms/test_form.dart';
import 'package:aquarium_journal/services/test_visibility_service.dart';
import 'package:aquarium_journal/widgets/wizard_form_sheet.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('диалог центрирован по вертикали и не зависит от клавиатуры',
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
            onPressed: () => showWizardFormDialog<void>(
              context,
              (_, __) => const SizedBox(
                width: 300,
                height: 200,
                child: Center(child: Text('форма')),
              ),
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    final center = tester.getCenter(find.text('форма'));
    expect(center.dx, moreOrLessEquals(200, epsilon: 1));
    expect(center.dy, moreOrLessEquals(400, epsilon: 1));

    // Появление клавиатуры не сдвигает окно.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(tester.getCenter(find.text('форма')), center);
  });

  testWidgets('диалог возвращает результат закрытия', (tester) async {
    int? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () async {
              result = await showWizardFormDialog<int>(
                context,
                (_, __) => TextButton(
                  onPressed: () => Navigator.pop(context, 42),
                  child: const Text('готово'),
                ),
              );
            },
            child: const Text('открыть'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('готово'));
    await tester.pumpAndSettle();

    expect(result, 42);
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
                onPressed: () => showWizardFormDialog<DateTime?>(
                  context,
                  (_, wizard) => TestForm(
                    db: db,
                    aquariumId: aquariumId,
                    presetTypeId: typeId,
                    wizard: wizard,
                  ),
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

    // Нажатие на пробирку открывает калькулятор и убирает клавиатуру.
    await tester.tap(find.byTooltip('Калькулятор теста'));
    await tester.pumpAndSettle();

    expect(find.byType(GhTitrationScreen), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });
}