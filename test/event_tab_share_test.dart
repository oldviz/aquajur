import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aquarium_journal/widgets/event_tab_view.dart';

void main() {
  final day1 = DateTime(2026, 12, 10, 9);
  final day2 = DateTime(2026, 12, 12, 15);

  Widget wrap({
    required bool showAll,
    void Function(DateTime day)? onShareDay,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: EventTabView<DateTime>(
          items: [day1, day2],
          getDate: (d) => d,
          getItemLabel: (d) => 'запись',
          itemBuilder: (_, d) => ListTile(title: Text('$d')),
          showAll: showAll,
          onShowAllChanged: (_) {},
          onShareDay: onShareDay,
        ),
      ),
    );
  }

  testWidgets('кнопка «Поделиться» в режиме дня передаёт выбранную дату',
      (tester) async {
    DateTime? shared;
    await tester.pumpWidget(wrap(showAll: false, onShareDay: (d) => shared = d));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Поделиться записями за день'));
    expect(shared, DateTime(2026, 12, 12));
  });

  testWidgets('после перехода на старый день передаётся эта дата',
      (tester) async {
    DateTime? shared;
    await tester.pumpWidget(wrap(showAll: false, onShareDay: (d) => shared = d));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Поделиться записями за день'));
    expect(shared, DateTime(2026, 12, 10));
  });

  testWidgets('в режиме «Показать всё» кнопки нет', (tester) async {
    await tester.pumpWidget(wrap(showAll: true, onShareDay: (_) {}));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Поделиться записями за день'), findsNothing);
  });

  testWidgets('без колбэка кнопки нет', (tester) async {
    await tester.pumpWidget(wrap(showAll: false));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Поделиться записями за день'), findsNothing);
  });
}
