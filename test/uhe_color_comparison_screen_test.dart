import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/screens/uhe_color_comparison_screen.dart';
import 'package:aquarium_journal/services/screen_profile_service.dart';

void main() {
  late ScreenProfileService profile;

  setUp(() {
    UheColorComparisonScreen.resetLayoutCache();
    SharedPreferences.setMockInitialValues({});
    profile = ScreenProfileService();
  });

  tearDown(() => profile.dispose());

  Widget wrap(Widget child) {
    return ChangeNotifierProvider<ScreenProfileService>.value(
      value: profile,
      child: MaterialApp(home: child),
    );
  }

  const screen = UheColorComparisonScreen(
    testName: 'NO3',
    displayName: 'Нитраты',
  );

  /// cos/sin угла поворота пары кювет: первый Transform-потомок
  /// OverflowBox — это Transform.rotate всей пары (ближе к корню
  /// находится только Transform эффекта растяжения прокрутки).
  ({double cos, double sin}) pairRotation(WidgetTester tester) {
    final transform = tester.widget<Transform>(
      find
          .descendant(
            of: find.byType(OverflowBox),
            matching: find.byType(Transform),
          )
          .first,
    );
    final m = transform.transform.storage;
    return (cos: m[0], sin: m[1]);
  }

  testWidgets('сохранённая раскладка применяется сразу, без прокрутки',
      (tester) async {
    SharedPreferences.setMockInitialValues({'uhe_circle_layout': 2});
    await tester.pumpWidget(wrap(screen));

    // Первый кадр: раскладка ещё читается, пара не рисуется в позиции 0.
    expect(find.text('Реактив'), findsNothing);

    await tester.pump();
    expect(find.text('Реактив'), findsOneWidget);

    // Поворот 2 × 90° = 180° применён мгновенно.
    var r = pairRotation(tester);
    expect(r.cos, moreOrLessEquals(-1));
    expect(r.sin, moreOrLessEquals(0));

    // Если бы шёл анимационный «довод», угол менялся бы между кадрами.
    await tester.pump(const Duration(milliseconds: 100));
    r = pairRotation(tester);
    expect(r.cos, moreOrLessEquals(-1));
    expect(r.sin, moreOrLessEquals(0));

    await tester.pump(const Duration(milliseconds: 400));
    r = pairRotation(tester);
    expect(r.cos, moreOrLessEquals(-1));
    expect(r.sin, moreOrLessEquals(0));
  });

  testWidgets('повторный вход: раскладка из кеша уже в первом кадре',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'uhe_circle_layout': 1,
      'uhe_circle_swapped': true,
    });
    await tester.pumpWidget(wrap(screen));
    await tester.pump();
    await tester.pumpAndSettle();

    // Выход с экрана и повторный вход.
    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pumpWidget(wrap(screen));

    // Первый же кадр — на сохранённом месте, без ожидания чтения prefs.
    expect(find.text('Реактив'), findsOneWidget);
    final r = pairRotation(tester);
    expect(r.cos, moreOrLessEquals(0));
    expect(r.sin, moreOrLessEquals(1));
  });

  testWidgets('поворот кнопкой «Повернуть» анимируется', (tester) async {
    await tester.pumpWidget(wrap(screen));
    await tester.pump();

    expect(find.text('Повернуть'), findsOneWidget);
    expect(find.text('Повернуть кюветы'), findsNothing);

    await tester.tap(find.text('Повернуть'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Анимация в процессе: угол строго между 0° и 90°.
    final mid = pairRotation(tester);
    expect(mid.cos, lessThan(1));
    expect(mid.cos, greaterThan(0));
    expect(mid.sin, greaterThan(0));

    await tester.pumpAndSettle();
    final end = pairRotation(tester);
    expect(end.cos, moreOrLessEquals(0));
    expect(end.sin, moreOrLessEquals(1));
  });

  testWidgets('«Переставить» анимированно меняет кюветы местами',
      (tester) async {
    await tester.pumpWidget(wrap(screen));
    await tester.pump();

    final reagentX0 = tester.getCenter(find.text('Реактив')).dx;
    final waterX0 = tester.getCenter(find.text('Вода')).dx;
    expect(reagentX0, lessThan(waterX0));

    await tester.tap(find.text('Переставить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Анимация в процессе: кюветы едут навстречу друг другу.
    final reagentXMid = tester.getCenter(find.text('Реактив')).dx;
    final waterXMid = tester.getCenter(find.text('Вода')).dx;
    expect(reagentXMid, greaterThan(reagentX0));
    expect(waterXMid, lessThan(waterX0));
    expect(reagentXMid, lessThan(waterXMid));

    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Реактив')).dx,
      greaterThan(tester.getCenter(find.text('Вода')).dx),
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('uhe_circle_swapped'), isTrue);

    // Повторное нажатие возвращает исходный порядок.
    await tester.tap(find.text('Переставить'));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Реактив')).dx,
      lessThan(tester.getCenter(find.text('Вода')).dx),
    );
    expect(prefs.getBool('uhe_circle_swapped'), isFalse);
  });

  testWidgets('сохранённая перестановка применяется сразу, без анимации',
      (tester) async {
    SharedPreferences.setMockInitialValues({'uhe_circle_swapped': true});
    await tester.pumpWidget(wrap(screen));
    await tester.pump();

    final reagentX = tester.getCenter(find.text('Реактив')).dx;
    final waterX = tester.getCenter(find.text('Вода')).dx;
    expect(reagentX, greaterThan(waterX));

    // Если бы шёл анимационный «довод», позиции менялись бы между кадрами.
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(find.text('Реактив')).dx, reagentX);
    expect(tester.getCenter(find.text('Вода')).dx, waterX);
  });

  testWidgets('ползунок обновляет результат', (tester) async {
    await tester.pumpWidget(wrap(screen));
    await tester.pump();

    // NO3, позиция 50 -> 40.00 мг/л.
    expect(find.text('40.00 мг/л'), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(1000, 0));
    await tester.pumpAndSettle();

    // Позиция 100 -> 150.00 мг/л.
    expect(find.text('150.00 мг/л'), findsOneWidget);
  });

  testWidgets('ГОТОВО возвращает текущее значение ползунка', (tester) async {
    double? result;
    await tester.pumpWidget(wrap(Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await Navigator.push<double>(
            context,
            MaterialPageRoute(builder: (_) => screen),
          );
        },
        child: const Text('открыть'),
      ),
    )));

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(1000, 0));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ГОТОВО'));
    await tester.pumpAndSettle();

    expect(result, 150.0);
  });
}