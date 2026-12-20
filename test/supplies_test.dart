import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aquarium_journal/core/catalog.dart';
import 'package:aquarium_journal/database/app_database.dart';
import 'package:aquarium_journal/screens/knowledge_base_screen.dart';
import 'package:aquarium_journal/services/encyclopedia_service.dart';
import 'package:aquarium_journal/services/notification_service.dart';
import 'package:aquarium_journal/services/reminder_engine.dart';
import 'package:aquarium_journal/widgets/form_helpers.dart';
import 'package:aquarium_journal/widgets/type_picker.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('чистая математика сроков', () {
    test('addMonths прижимает день к концу месяца', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
      expect(addMonths(DateTime(2026, 3, 15), 12), DateTime(2027, 3, 15));
      expect(addMonths(DateTime(2026, 12, 10), 2), DateTime(2027, 2, 10));
    });

    test('эффективный срок = минимум из напечатанного и после вскрытия', () {
      final printed = DateTime(2027, 1, 1);
      expect(effectiveExpiry(printed, null, null), printed);
      expect(effectiveExpiry(printed, DateTime(2026, 12, 1), null), printed);
      expect(effectiveExpiry(printed, DateTime(2026, 12, 1), 0), printed);
      // Вскрытие + месяц раньше напечатанного — берём его.
      expect(
        effectiveExpiry(printed, DateTime(2026, 6, 1), 3),
        DateTime(2026, 9, 1),
      );
      // Вскрытие + срок позже напечатанного — остаётся напечатанный.
      expect(
        effectiveExpiry(printed, DateTime(2026, 12, 1), 6),
        printed,
      );
    });

    test('якоря напоминаний: за 30, за 7 и в день срока', () {
      final anchors = supplyAnchors(DateTime(2027, 1, 31));
      expect(anchors, [
        DateTime(2027, 1, 1),
        DateTime(2027, 1, 24),
        DateTime(2027, 1, 31),
      ]);
    });
  });

  group('репозиторий запасов', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> add(String name,
        {String barcode = '',
        bool remind = true,
        DateTime? expiry}) async {
      await db.saveSupply(
        name: name,
        supplyType: 'Корма',
        purchaseDate: DateTime(2026, 12, 1),
        expiryDate: expiry ?? DateTime(2027, 6, 1),
        barcode: barcode,
        remind: remind,
      );
    }

    test('значения по умолчанию и архив', () async {
      await add('Tetra: Хлопья');
      var rows = await db.watchSupplies().first;
      expect(rows.single.remind, isTrue);
      expect(rows.single.archived, isFalse);
      expect(rows.single.barcode, '');

      await db.setSupplyArchived(rows.single.id, true);
      expect(await db.watchSupplies().first, isEmpty);
      final archived = await db.watchSupplies(archived: true).first;
      expect(archived.single.name, 'Tetra: Хлопья');
    });

    test('удаление и восстановление', () async {
      await add('JBL: Гранулы');
      final row = (await db.watchSupplies().first).single;
      await db.softDeleteSupply(row.id);
      expect(await db.watchSupplies().first, isEmpty);
      await db.restoreSupply(row.id);
      expect(await db.watchSupplies().first, hasLength(1));
    });

    test('поиск по штрихкоду: последняя запись, удалённые игнорируются',
        () async {
      await add('Старая', barcode: '4600000000001');
      // updatedAt хранится в секундах — записи должны разойтись во времени.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await add('Новая', barcode: '4600000000001');
      final found = await db.findSupplyByBarcode('4600000000001');
      expect(found?.name, 'Новая');
      expect(await db.findSupplyByBarcode(''), isNull);
      expect(await db.findSupplyByBarcode('0000'), isNull);

      await db.softDeleteSupply(found!.id);
      final older = await db.findSupplyByBarcode('4600000000001');
      expect(older?.name, 'Старая');
    });
  });

  group('синхронизация запасов', () {
    test('импорт старого бандла: отсутствующие поля получают дефолты',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      // Ключи — как в реальном экспорте (SELECT *): snake_case.
      await db.mergeBundle({
        'supplies': [
          {
            'id': 's1',
            'name': 'Tetra: Хлопья',
            'supply_type': 'Корма',
            'purchase_date': DateTime(2026, 12, 1).toIso8601String(),
            'expiry_date': DateTime(2027, 6, 1).toIso8601String(),
            'updated_at': DateTime(2026, 12, 1, 12).toIso8601String(),
            'deleted': false,
          },
          {
            'id': 's2',
            'name': 'Sera: Тест',
            'supply_type': 'Тесты',
            'purchase_date': DateTime(2026, 12, 1).toIso8601String(),
            'expiry_date': DateTime(2027, 6, 1).toIso8601String(),
            'opened_at': DateTime(2026, 12, 10).toIso8601String(),
            'shelf_life_months': 6,
            'package_size': 250,
            'package_unit': 'ml',
            'barcode': '123',
            'remind': false,
            'archived': true,
            'updated_at': DateTime(2026, 12, 1, 12).toIso8601String(),
            'deleted': false,
          },
        ],
      });

      final rows = await (db.select(db.supplies)
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();
      expect(rows[0].openedAt, isNull);
      expect(rows[0].shelfLifeMonths, isNull);
      expect(rows[0].packageSize, isNull);
      expect(rows[0].packageUnit, 'g');
      expect(rows[0].remind, isTrue);
      expect(rows[0].archived, isFalse);
      expect(rows[1].openedAt, DateTime(2026, 12, 10));
      expect(rows[1].shelfLifeMonths, 6);
      expect(rows[1].packageSize, 250);
      expect(rows[1].packageUnit, 'ml');
      expect(rows[1].remind, isFalse);
      expect(rows[1].archived, isTrue);

      final bundle = await db.exportBundle();
      expect(bundle['supplies'], hasLength(2));
    });
  });

  group('напоминания о сроках годности', () {
    late AppDatabase db;
    late NotificationService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'notif_global_enabled': true});
      db = AppDatabase(NativeDatabase.memory());
      service = NotificationService(db);
      await service.init();
    });

    tearDown(() async {
      service.dispose();
      await db.close();
    });

    Future<String> add(DateTime expiry,
        {bool remind = true, bool archived = false}) async {
      await db.saveSupply(
        name: 'Tetra: Хлопья',
        supplyType: 'Корма',
        purchaseDate: DateTime(2026, 12, 1),
        expiryDate: expiry,
        remind: remind,
      );
      final row = (await db.select(db.supplies).get()).last;
      if (archived) await db.setSupplyArchived(row.id, true);
      return row.id;
    }

    test('глобальный выключатель снимает всё', () async {
      await add(DateTime.now().add(const Duration(days: 100)));
      await service.setGlobalEnabled(false);
      expect(await service.computeSupplyReminders(), isEmpty);
    });

    test('будущий срок: три якоря (30/7/0)', () async {
      final expiry = DateTime.now().add(const Duration(days: 100));
      await add(expiry);
      final dues = await service.computeSupplyReminders();
      expect(dues.map((d) => d.offsetDays), [30, 7, 0]);
      final e = DateTime(expiry.year, expiry.month, expiry.day);
      expect(dues[0].anchor, e.subtract(const Duration(days: 30)));
      expect(dues[1].anchor, e.subtract(const Duration(days: 7)));
      expect(dues[2].anchor, e);
    });

    test('доставленное предупреждение не повторяется', () async {
      final expiry = DateTime.now().add(const Duration(days: 20));
      final id = await add(expiry);
      final dues = await service.computeSupplyReminders();
      final warning = dues.firstWhere((d) => d.offsetDays == 30);
      // Отметка в прошлом — предупреждение уже доставлено.
      await service.setSupplyFireMark(
        id,
        30,
        warning.anchor,
        DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
      );
      final after = await service.computeSupplyReminders();
      expect(after.where((d) => d.offsetDays == 30), isEmpty);
      expect(after.where((d) => d.offsetDays == 7), isNotEmpty);
    });

    test('архив и выключенные напоминания не участвуют', () async {
      await add(DateTime.now().add(const Duration(days: 100)),
          archived: true);
      await add(DateTime.now().add(const Duration(days: 100)),
          remind: false);
      expect(await service.computeSupplyReminders(), isEmpty);
    });

    test('вскрытие укорачивает срок и сдвигает якоря', () async {
      final now = DateTime.now();
      await db.saveSupply(
        name: 'Sera: Капли',
        supplyType: 'Тесты',
        purchaseDate: now,
        expiryDate: now.add(const Duration(days: 200)),
        openedAt: now,
        shelfLifeMonths: 1,
      );
      final dues = await service.computeSupplyReminders();
      final expected = addMonths(DateTime(now.year, now.month, now.day), 1);
      for (final d in dues) {
        expect(d.expiry, expected);
      }
    });
  });

  test('миграция 18→20: колонки ёмкости добавляются к существующей таблице',
      () async {
    final dir = Directory.systemTemp.createTempSync('aq_supply_migration');
    final file = File('${dir.path}/db.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));

    final db1 = AppDatabase(NativeDatabase(file));
    await db1.saveSupply(
      name: 'Tetra: Хлопья',
      supplyType: 'Корма',
      purchaseDate: DateTime(2026, 12, 1),
      expiryDate: DateTime(2027, 6, 1),
    );
    // Имитируем схему 18: колонок ёмкости нет.
    await db1.customStatement('ALTER TABLE supplies DROP COLUMN package_size');
    await db1.customStatement('ALTER TABLE supplies DROP COLUMN package_unit');
    await db1.customStatement('PRAGMA user_version = 18');
    await db1.close();

    final db2 = AppDatabase(NativeDatabase(file));
    addTearDown(db2.close);
    final row = (await db2.select(db2.supplies).get()).single;
    expect(row.packageSize, isNull);
    expect(row.packageUnit, 'g');

    await db2.saveSupply(
      id: row.id,
      name: row.name,
      supplyType: row.supplyType,
      purchaseDate: row.purchaseDate,
      expiryDate: row.expiryDate,
      packageSize: 100,
      packageUnit: 'ml',
    );
    final updated = (await db2.select(db2.supplies).get()).single;
    expect(updated.packageSize, 100);
    expect(updated.packageUnit, 'ml');
  });

  group('экран «База знаний»', () {
    late AppDatabase db;
    late EncyclopediaService encyclopedia;
    late EncyclopediaFilterService encyclopediaFilter;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      encyclopedia = EncyclopediaService();
      encyclopedia.seed([
        const EncyclopediaSpecies(id: 'x', name: 'Вид', type: 'Рыбы'),
      ]);
      encyclopediaFilter = EncyclopediaFilterService();
      await encyclopediaFilter.init();
    });

    tearDown(() async {
      encyclopedia.dispose();
      encyclopediaFilter.dispose();
      await db.close();
    });

    Widget wrap({int initialTab = 1}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<EncyclopediaService>.value(
                value: encyclopedia),
            ChangeNotifierProvider<EncyclopediaFilterService>.value(
                value: encyclopediaFilter),
            Provider<AppDatabase>.value(value: db),
          ],
          child: MaterialApp(
            home: KnowledgeBaseScreen(db: db, initialTab: initialTab),
          ),
        );

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    }

    testWidgets('добавление запаса через форму и архивирование',
        (tester) async {
      tester.view.physicalSize = const Size(393, 850);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(top: 30);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.text('Запасов пока нет'), findsOneWidget);

      // FAB открывает форму: шаг типа → детали.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(WizardTypeStep),
        matching: find.text('Корма'),
      ));
      await tester.pumpAndSettle();

      // Окно формы не перекрывает статус-бар (30 px).
      expect(
        tester.getTopLeft(find.text('Корма')).dy,
        greaterThan(30),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Бренд: Название'),
        'Tetra: Хлопья',
      );
      // Ёмкость упаковки: 100 мл. Ширина поля не меняется при
      // переключении единиц (галочка выбранного сегмента убрана).
      final capacityFinder = find.widgetWithText(TextField, 'Ёмкость упаковки');
      await tester.enterText(capacityFinder, '100');
      final widthBefore = tester.getSize(capacityFinder).width;
      await tester.tap(find.text('мл'));
      await tester.pumpAndSettle();
      expect(tester.getSize(capacityFinder).width, widthBefore);

      // Поля дат — в одной строке и одной ширины.
      final dates = find.byType(FormDateTimeField);
      expect(
        tester.getSize(dates.at(0)).width,
        moreOrLessEquals(tester.getSize(dates.at(1)).width, epsilon: 1),
      );
      expect(
        tester.getTopLeft(dates.at(0)).dy,
        moreOrLessEquals(tester.getTopLeft(dates.at(1)).dy, epsilon: 1),
      );

      // Сохранение — в строке со штрихкодом; новый текст тумблера.
      expect(
        tester.getCenter(find.byTooltip('Сохранить')).dy,
        moreOrLessEquals(
          tester
              .getCenter(find.widgetWithText(TextField, 'Штрихкод (необязательно)'))
              .dy,
          epsilon: 8,
        ),
      );
      expect(find.text('Уведомления о сроках годности'), findsOneWidget);
      expect(find.text('месяц / неделя / день истечения'), findsOneWidget);

      // Кнопка сканера штрихкода на месте.
      expect(find.byTooltip('Сканировать штрихкод'), findsOneWidget);

      await tester.tap(find.byTooltip('Сохранить'));
      await tester.pumpAndSettle();

      // Запись в списке: бренд бейджем, название отдельно, ёмкость.
      expect(find.text('Tetra'), findsOneWidget);
      expect(find.text('Хлопья'), findsOneWidget);
      expect(find.textContaining('Годен до'), findsOneWidget);
      expect(find.textContaining('100 мл'), findsOneWidget);

      // Иконка в списке — цвета типа (как в фильтрах), не срока.
      final tileIcon = tester.widget<Icon>(find.descendant(
        of: find.byType(Card),
        matching: find.byIcon(Icons.set_meal_outlined),
      ));
      expect(tileIcon.color, Catalog.supplyTypeColor('Корма'));

      // В архив — запись исчезает из активного списка.
      await tester.tap(find.byTooltip('Действия'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('В архив'));
      await tester.pumpAndSettle();
      expect(find.text('Запасов пока нет'), findsOneWidget);

      // Кнопка «Архив» показывает архивные записи.
      await tester.tap(find.byTooltip('Архив'));
      await tester.pumpAndSettle();
      expect(find.text('Хлопья'), findsOneWidget);

      await unmount(tester);
    });
  });
}
