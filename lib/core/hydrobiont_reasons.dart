/// Причины движения обитателей: приход (Доселение, Рождение)
/// и уход (Отселение, Гибель). Коды хранятся в БД и синхронизации,
/// названия и пиктограммы — в интерфейсе. Новые причины добавляются
/// сюда без миграции БД.
library;

class HydrobiontReason {
  final String code;
  final String label;

  /// true — приход (action 'added'), false — уход (action 'removed').
  final bool incoming;

  const HydrobiontReason(this.code, this.label, this.incoming);
}

const List<HydrobiontReason> kHydrobiontReasons = [
  HydrobiontReason('stock', 'Доселение', true),
  HydrobiontReason('birth', 'Рождение', true),
  HydrobiontReason('rehome', 'Отселение', false),
  HydrobiontReason('death', 'Гибель', false),
];

/// Обобщённая причина по направлению — для старых записей и записей
/// из старых версий приложения.
String defaultReasonForAction(String action) =>
    action == 'removed' ? 'rehome' : 'stock';

/// Причина по коду; неизвестный код заменяется обобщённой причиной
/// направления.
HydrobiontReason reasonByCode(String code, String action) {
  for (final r in kHydrobiontReasons) {
    if (r.code == code) return r;
  }
  return reasonByCode(defaultReasonForAction(action), action);
}

/// Валидная причина записи: сохранённая, если она известна и согласуется
/// с направлением, иначе обобщённая по направлению.
String normalizeReason(String? reason, String action) {
  if (reason != null && reason.isNotEmpty) {
    for (final r in kHydrobiontReasons) {
      if (r.code == reason && r.incoming == (action != 'removed')) {
        return reason;
      }
    }
  }
  return defaultReasonForAction(action);
}

/// Причины, доступные для направления.
List<HydrobiontReason> reasonsForAction(String action) => kHydrobiontReasons
    .where((r) => r.incoming == (action != 'removed'))
    .toList();
