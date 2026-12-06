import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/screens/encyclopedia_species_screen.dart';
import 'package:aquarium_journal/screens/tabs/encyclopedia_tab.dart';
import 'package:aquarium_journal/services/encyclopedia_service.dart';

void main() {
  final neonJson = <String, dynamic>{
    'name': 'Неон',
    'type': 'Рыбы',
    'latin': 'Paracheirodon spp.',
    'temperature': '22–26 °C',
    'gh': '2–10 °dGH',
    'aggression': 'мирная',
    'photos': [
      'photos/a.jpg',
      {'src': 'photos/b.jpg', 'caption': 'Стайка'},
    ],
    'variants': [
      {
        'name': 'Красный неон',
        'latin': 'P. axelrodi',
        'temperature': '24–28 °C',
      },
      {
        'name': 'Чёрный неон',
        'photos': ['photos/c.jpg'],
      },
    ],
  };

  group('модель Справочника', () {
    test('базовые поля, фото и подписи', () {
      final s = EncyclopediaSpecies.fromJson(neonJson, 'neon');
      expect(s.name, 'Неон');
      expect(s.type, 'Рыбы');
      expect(s.fields['temperature'], '22–26 °C');
      expect(s.photos.length, 2);
      expect(s.photos[0].asset, 'assets/encyclopedia/photos/a.jpg');
      expect(s.photos[0].caption, isNull);
      expect(s.photos[1].caption, 'Стайка');
    });

    test('подвид перекрывает заполненное и наследует остальное', () {
      final s = EncyclopediaSpecies.fromJson(neonJson, 'neon');
      // Красный неон: своя температура и латынь, GH от базы.
      expect(s.fieldsFor(0)['temperature'], '24–28 °C');
      expect(s.fieldsFor(0)['gh'], '2–10 °dGH');
      expect(s.latinFor(0), 'P. axelrodi');
      expect(s.photosFor(0).length, 2); // фото наследуются
      // Чёрный неон: свои фото, температура и латынь от базы.
      expect(s.fieldsFor(1)['temperature'], '22–26 °C');
      expect(s.latinFor(1), 'Paracheirodon spp.');
      expect(s.photosFor(1).single.asset, endsWith('c.jpg'));
      expect(s.nameFor(-1), 'Неон');
      expect(s.nameFor(0), 'Красный неон');
    });

    test('неизвестные параметры сохраняются (формат расширяем)', () {
      final s = EncyclopediaSpecies.fromJson(neonJson, 'neon');
      expect(s.fields['aggression'], 'мирная');
    });
  });

  group('вкладка Справочника', () {
    late EncyclopediaService service;
    late EncyclopediaFilterService filter;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      service = EncyclopediaService();
      service.seed([
        EncyclopediaSpecies.fromJson(neonJson, 'neon'),
        const EncyclopediaSpecies(
            id: 'anubias', name: 'Анубиас', type: 'Растения'),
        const EncyclopediaSpecies(
            id: 'cherry', name: 'Вишня', type: 'Ракообразные'),
      ]);
      filter = EncyclopediaFilterService();
      await filter.init();
    });

    tearDown(() {
      service.dispose();
      filter.dispose();
    });

    Widget wrap() {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<EncyclopediaService>.value(value: service),
          ChangeNotifierProvider<EncyclopediaFilterService>.value(
              value: filter),
        ],
        child: const MaterialApp(home: Scaffold(body: EncyclopediaTab())),
      );
    }

    testWidgets('алфавитный список, без даты и «Показать всё»',
        (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.text('Показать всё'), findsNothing);
      expect(find.text('шт'), findsNothing);
      expect(find.text('Видов: 3'), findsOneWidget);
      // Под названием — латынь, а не тип (тип показывает пиктограмма).
      expect(find.text('Paracheirodon spp.'), findsOneWidget);
      expect(find.text('Рыбы'), findsNothing);

      final a = tester.getTopLeft(find.text('Анубиас')).dy;
      final v = tester.getTopLeft(find.text('Вишня')).dy;
      final n = tester.getTopLeft(find.text('Неон')).dy;
      expect(a, lessThan(v));
      expect(v, lessThan(n));
    });

    testWidgets('фильтр скрывает тип, состояние независимо', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Рыбы — показано'));
      await tester.pumpAndSettle();

      expect(find.text('Неон'), findsNothing);
      expect(find.text('Видов: 2'), findsOneWidget);
    });

    testWidgets('тап по виду открывает статью', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Неон'));
      await tester.pumpAndSettle();

      expect(find.byType(EncyclopediaSpeciesScreen), findsOneWidget);
    });
  });

  group('статья о виде', () {
    testWidgets('переключение подвида меняет значения', (tester) async {
      final s = EncyclopediaSpecies.fromJson(neonJson, 'neon');
      await tester.pumpWidget(MaterialApp(
        home: EncyclopediaSpeciesScreen(species: s),
      ));
      await tester.pumpAndSettle();

      expect(find.text('22–26 °C'), findsOneWidget);
      expect(find.text('Красный неон'), findsOneWidget);

      await tester.tap(find.text('Красный неон'));
      await tester.pumpAndSettle();

      expect(find.text('24–28 °C'), findsOneWidget);
      expect(find.text('22–26 °C'), findsNothing);
      // GH унаследован от базы.
      expect(find.text('2–10 °dGH'), findsOneWidget);
    });

    testWidgets('без фото — плейсхолдер', (tester) async {
      const s = EncyclopediaSpecies(id: 'x', name: 'Вид', type: 'Рыбы');
      await tester.pumpWidget(const MaterialApp(
        home: EncyclopediaSpeciesScreen(species: s),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Фото пока нет'), findsOneWidget);
    });

    testWidgets('много подвидов — выпадающий список вместо чипов',
        (tester) async {
      final s = EncyclopediaSpecies(
        id: 'many',
        name: 'Вид',
        type: 'Рыбы',
        variants: List.generate(
          5,
          (i) => EncyclopediaVariant(name: 'Подвид $i'),
        ),
      );
      await tester.pumpWidget(MaterialApp(
        home: EncyclopediaSpeciesScreen(species: s),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(DropdownButton<int>), findsOneWidget);

      // Выбор подвида через список меняет значения.
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подвид 2').last);
      await tester.pumpAndSettle();
      // Заголовок статьи и выбранный пункт списка.
      expect(find.text('Подвид 2'), findsNWidgets(2));
    });
  });
}