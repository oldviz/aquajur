import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aquarium_journal/widgets/scroll_edge_fades.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 60,
            child: ScrollEdgeFades(color: Colors.white, child: child),
          ),
        ),
      ),
    );
  }

  Widget list(int items) {
    return ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (var i = 0; i < items; i++)
          SizedBox(width: 100, child: Center(child: Text('элемент $i'))),
      ],
    );
  }

  testWidgets('градиент только справа, пока впереди есть контент',
      (tester) async {
    await tester.pumpWidget(wrap(list(10)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edge_fade_right')), findsOneWidget);
    expect(find.byKey(const Key('edge_fade_left')), findsNothing);
  });

  testWidgets('после прокрутки до конца градиент только слева',
      (tester) async {
    await tester.pumpWidget(wrap(list(10)));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(-1000, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edge_fade_left')), findsOneWidget);
    expect(find.byKey(const Key('edge_fade_right')), findsNothing);
  });

  testWidgets('в середине прокрутки градиенты с обеих сторон', (tester) async {
    await tester.pumpWidget(wrap(list(10)));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(-300, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edge_fade_left')), findsOneWidget);
    expect(find.byKey(const Key('edge_fade_right')), findsOneWidget);
  });

  testWidgets('без переполнения градиентов нет', (tester) async {
    await tester.pumpWidget(wrap(list(2)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edge_fade_left')), findsNothing);
    expect(find.byKey(const Key('edge_fade_right')), findsNothing);
  });
}