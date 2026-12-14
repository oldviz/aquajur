import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aquarium_journal/widgets/event_tab_view.dart';

void main() {
  // Регрессия: на узком экране (393 dp) дата в шапке должна получать
  // достаточно ширины, чтобы не обрезаться при увеличенном шрифте.
  // Тестовый шрифт шире реального, поэтому проверяем бюджет ширины,
  // а не отсутствие многоточия.
  testWidgets('дата получает не меньше 120 dp при ширине экрана 393',
      (tester) async {
    tester.view.physicalSize = const Size(393, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EventTabView<DateTime>(
          items: [DateTime(2026, 12, 14, 10)],
          getDate: (d) => d,
          getItemLabel: (d) => 'x',
          itemBuilder: (_, d) => ListTile(title: Text('$d')),
          showAll: false,
          onShowAllChanged: (_) {},
          onShareDay: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.text('14.12.2026')).width,
      greaterThanOrEqualTo(120),
    );
  });
}
