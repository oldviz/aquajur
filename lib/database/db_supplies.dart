part of 'app_database.dart';

/// Запасы (корма, тесты, лекарства…): одна запись = одна упаковка.
extension SuppliesRepo on AppDatabase {
  Stream<List<Supply>> watchSupplies({bool archived = false}) =>
      (select(supplies)
            ..where((t) =>
                t.deleted.equals(false) & t.archived.equals(archived))
            ..orderBy([(t) => OrderingTerm.asc(t.expiryDate)]))
          .watch();

  Future<List<Supply>> activeSupplies() => (select(supplies)
        ..where((t) =>
            t.deleted.equals(false) &
            t.archived.equals(false) &
            t.remind.equals(true)))
      .get();

  Future<void> saveSupply({
    String? id,
    required String name,
    required String supplyType,
    required DateTime purchaseDate,
    required DateTime expiryDate,
    DateTime? openedAt,
    int? shelfLifeMonths,
    double? packageSize,
    String packageUnit = 'g',
    String barcode = '',
    bool remind = true,
  }) async {
    await into(supplies).insert(
      SuppliesCompanion.insert(
        id: id ?? newId(),
        name: name,
        supplyType: supplyType,
        purchaseDate: purchaseDate,
        expiryDate: expiryDate,
        openedAt: Value(openedAt),
        shelfLifeMonths: Value(shelfLifeMonths),
        packageSize: Value(packageSize),
        packageUnit: Value(packageUnit),
        barcode: Value(barcode.trim()),
        remind: Value(remind),
        updatedAt: DateTime.now(),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<void> setSupplyArchived(String id, bool archived) =>
      (update(supplies)..where((t) => t.id.equals(id))).write(
        SuppliesCompanion(
          archived: Value(archived),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> softDeleteSupply(String id) =>
      (update(supplies)..where((t) => t.id.equals(id))).write(
        SuppliesCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> restoreSupply(String id) =>
      (update(supplies)..where((t) => t.id.equals(id))).write(
        SuppliesCompanion(
          deleted: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// Последняя неудалённая запись с таким штрихкодом — для быстрого
  /// повторного ввода той же покупки.
  Future<Supply?> findSupplyByBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final rows = await (select(supplies)
          ..where((t) => t.barcode.equals(code) & t.deleted.equals(false))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }
}
