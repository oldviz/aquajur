import 'package:drift/drift.dart';

class Aquariums extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get volume => integer()();
  RealColumn get lengthCm => real()();
  RealColumn get widthCm => real()();
  RealColumn get heightCm => real()();
  RealColumn get glassThicknessMm => real().withDefault(const Constant(5.0))();
  RealColumn get airGapCm => real().withDefault(const Constant(3.0))();
  RealColumn get substrateHeightCm => real().withDefault(const Constant(0.0))();
  RealColumn get substrateDisplacementFactor => real().withDefault(const Constant(0.25))();

  /// Бэкенд умного дома аквариума: 'ha' | 'sls' | 'off'.
  TextColumn get smartBackend => text().withDefault(const Constant('ha'))();

  // Home Assistant (переопределение глобальных настроек; пусто = общий сервер)
  TextColumn get haBaseUrl => text().nullable()();
  TextColumn get haAccessToken => text().nullable()();
  TextColumn get haTempEntityId => text().nullable()();

  // SLS-шлюз (переопределение глобальных настроек; пусто = общий шлюз)
  TextColumn get slsBaseUrl => text().nullable()();
  TextColumn get slsToken => text().nullable()();
  TextColumn get slsTempDev => text().nullable()();

  DateTimeColumn get launchDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class AquariumLights extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get lightType => text()();
  RealColumn get powerW => real()();
  TextColumn get startTime => text()();
  TextColumn get endTime => text()();

  /// Entity ID выключателя/реле света в Home Assistant
  /// (например: switch.aquarium_light). Пусто = свет не управляется.
  TextColumn get haSwitchEntityId => text().nullable()();

  /// Адрес устройства света в SLS-шлюзе (ieee/nwk/FriendlyName).
  TextColumn get slsDev => text().nullable()();

  /// Имя состояния канала реле в SLS: 'state' для одноканальных,
  /// 'state_l1'…'state_lN' для многоканальных.
  TextColumn get slsChannel => text().withDefault(const Constant('state'))();

  /// Несколько временных диапазонов SLS-расписания: JSON-массив
  /// [{"start":"HH:MM","end":"HH:MM"}, …]. startTime/endTime хранят
  /// первый диапазон для обратной совместимости.
  TextColumn get schedules => text().withDefault(const Constant('[]'))();

  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TestTypes extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  BoolColumn get isDefault => boolean()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class WaterTests extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get testTypeId => text().references(TestTypes, #id)();
  TextColumn get value => text()();
  DateTimeColumn get testDate => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class FertilizerTypes extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  BoolColumn get isDefault => boolean()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class FertilizerApplications extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get fertilizerTypeId => text().references(FertilizerTypes, #id)();
  RealColumn get dosage => real()();
  RealColumn get totalAmount => real()();
  DateTimeColumn get actionDate => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class MaintenanceRecords extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get maintenanceType => text()();
  RealColumn get volumeOrAmount => real()();
  DateTimeColumn get actionDate => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Hydrobionts extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get species => text()();
  IntColumn get quantity => integer()();
  TextColumn get action => text()(); // 'added' or 'removed'
  // Причина движения: stock/birth/rehome/death (core/hydrobiont_reasons).
  // Пустое значение (старые бандлы) заменяется обобщённой по action.
  TextColumn get reason => text().withDefault(const Constant(''))();
  TextColumn get hydrobiontType => text()();
  DateTimeColumn get actionDate => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Notes extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  TextColumn get content => text()();
  DateTimeColumn get noteDate => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Запасы (корма, тесты, лекарства…): одна запись = одна упаковка.
/// Глобальные для всех аквариумов. Эффективный срок годности =
/// минимум из напечатанного и «вскрытие + shelfLifeMonths».
class Supplies extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()(); // «Бренд: Название»
  TextColumn get supplyType => text()(); // Catalog.supplyTypes
  DateTimeColumn get purchaseDate => dateTime()();
  DateTimeColumn get expiryDate => dateTime()(); // напечатанный срок
  DateTimeColumn get openedAt => dateTime().nullable()();
  IntColumn get shelfLifeMonths => integer().nullable()();
  // Ёмкость упаковки: сколько-то граммов или миллилитров.
  RealColumn get packageSize => real().nullable()();
  TextColumn get packageUnit => text().withDefault(const Constant('g'))();
  TextColumn get barcode => text().withDefault(const Constant(''))();
  BoolColumn get remind => boolean().withDefault(const Constant(true))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Архив показаний температуры (SLS-бэкенд): приложение забирает
/// буфер с шлюза и копит историю у себя. id детерминированный
/// (аквариум + время) — точки с разных устройств не дублируются.
class TemperatureReadings extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().references(Aquariums, #id)();
  DateTimeColumn get time => dateTime()();
  RealColumn get value => real()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Правила напоминаний. [aquariumId] == null — глобальное умолчание,
/// иначе — переопределение/добавление для конкретного аквариума.
/// [category]: maintenance | tests | fertilizers.
/// [target]: конкретный тип события, '*' — вся группа,
/// '@each' — каждый тип отдельно (для тестов).
class NotificationRules extends Table {
  TextColumn get id => text()();
  TextColumn get aquariumId => text().nullable()();
  TextColumn get category => text()();
  TextColumn get target => text()();
  IntColumn get intervalDays => integer()();
  RealColumn get thresholdPercent =>
      real().withDefault(const Constant(30.0))();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}