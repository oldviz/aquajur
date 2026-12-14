import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/home_screen.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> makeAquarium(String name) => db.createAquarium(
        name: name,
        volume: 100,
        l: 80,
        w: 35,
        h: 45,
        glassThicknessMm: 6,
        airGapCm: 2,
        substrateHeightCm: 3,
        substrateDisplacementFactor: 0.5,
      );

  // drift watch-потоки при отмене ставят zero-timer; размонтируем
  // дерево и прокручиваем кадр, чтобы он сработал до конца теста.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('долгое нажатие переставляет плитку, порядок сохраняется',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ids = {
      'Аква A': await makeAquarium('Аква A'),
      'Аква B': await makeAquarium('Аква B'),
      'Аква C': await makeAquarium('Аква C'),
    };

    await tester.pumpWidget(MaterialApp(home: HomeScreen(db: db)));
    await tester.pumpAndSettle();

    // Порядок чтения сетки (сверху вниз, слева направо).
    int cmp(String a, String b) {
      final pa = tester.getTopLeft(find.text(a));
      final pb = tester.getTopLeft(find.text(b));
      if (pa.dy != pb.dy) return pa.dy.compareTo(pb.dy);
      return pa.dx.compareTo(pb.dx);
    }

    final order = ids.keys.toList()..sort(cmp);

    // Перетаскиваем первую плитку на место последней.
    final gesture =
        await tester.startGesture(tester.getCenter(find.text(order.first)));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(find.text(order.last)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final expected = [order[1], order[2], order[0]];
    expect(cmp(expected[0], expected[1]), lessThan(0));
    expect(cmp(expected[1], expected[2]), lessThan(0));

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('home_tile_order'),
      expected.map((n) => ids[n]).toList(),
    );

    // После пересоздания экрана порядок восстанавливается из настроек.
    await unmount(tester);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(db: db)));
    await tester.pumpAndSettle();

    expect(cmp(expected[0], expected[1]), lessThan(0));
    expect(cmp(expected[1], expected[2]), lessThan(0));

    await unmount(tester);
  });

  testWidgets('новый аквариум добавляется в конец сохранённого порядка',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final idA = await makeAquarium('Аква A');
    final idB = await makeAquarium('Аква B');
    SharedPreferences.setMockInitialValues({
      'home_tile_order': [idB, idA],
    });

    await tester.pumpWidget(MaterialApp(home: HomeScreen(db: db)));
    await tester.pumpAndSettle();

    int cmp(String a, String b) {
      final pa = tester.getTopLeft(find.text(a));
      final pb = tester.getTopLeft(find.text(b));
      if (pa.dy != pb.dy) return pa.dy.compareTo(pb.dy);
      return pa.dx.compareTo(pb.dx);
    }

    // Сохранённый порядок: B, A (в одной строке — B левее).
    expect(cmp('Аква B', 'Аква A'), lessThan(0));

    // Новый аквариум (самый свежий в БД) встаёт в конец, а не в начало.
    await makeAquarium('Аква New');
    await tester.pumpAndSettle();

    expect(cmp('Аква A', 'Аква New'), lessThan(0));

    await unmount(tester);
  });
}
