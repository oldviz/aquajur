import '../core/catalog.dart';
import 'hydrobiont_filter_service.dart';

/// Независимый фильтр типов для вкладки «Запасы»
/// (поведение как у фильтра обитателей, своё состояние).
class SupplyFilterService extends HydrobiontFilterService {
  SupplyFilterService()
      : super(
          prefsKey: 'supply_visible_types',
          types: Catalog.supplyTypes,
        );
}
