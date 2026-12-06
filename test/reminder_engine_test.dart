import 'package:flutter_test/flutter_test.dart';
import 'package:aquarium_journal/services/reminder_engine.dart';

void main() {
  group('убывание доли старой воды', () {
    test('три по 25 л в 250 л = 27.1%, а не 30% (сброса нет)', () {
      final state = computeWaterChangeState(
        [
          WaterChangeEvent(DateTime(2026, 1, 1), 25),
          WaterChangeEvent(DateTime(2026, 1, 3), 25),
          WaterChangeEvent(DateTime(2026, 1, 5), 25),
        ],
        250,
        30,
      );
      expect(state.lastReset, isNull);
      expect(state.oldFraction, closeTo(0.729, 1e-9));
      expect(state.replacedPercent, closeTo(27.1, 1e-6));
    });

    test('разовая подмена 75 л (30%) сбрасывает таймер', () {
      final d = DateTime(2026, 1, 1);
      final state = computeWaterChangeState(
        [WaterChangeEvent(d, 75)],
        250,
        30,
      );
      expect(state.lastReset, d);
      expect(state.oldFraction, 1.0);
    });

    test('после сброса мелкие подмены не сбрасывают повторно', () {
      final reset = DateTime(2026, 1, 1);
      final state = computeWaterChangeState(
        [
          WaterChangeEvent(reset, 75),
          WaterChangeEvent(DateTime(2026, 1, 3), 10),
          WaterChangeEvent(DateTime(2026, 1, 5), 15),
        ],
        250,
        30,
      );
      expect(state.lastReset, reset);
      // 0.96 * 0.94 = 0.9024
      expect(state.oldFraction, closeTo(0.9024, 1e-9));
    });

    test('четыре по 25 л добирают порог и сбрасывают на четвёртой', () {
      final fourth = DateTime(2026, 1, 7);
      final state = computeWaterChangeState(
        [
          WaterChangeEvent(DateTime(2026, 1, 1), 25),
          WaterChangeEvent(DateTime(2026, 1, 3), 25),
          WaterChangeEvent(DateTime(2026, 1, 5), 25),
          WaterChangeEvent(fourth, 25),
        ],
        250,
        30,
      );
      // 0.9^4 = 0.6561 <= 0.70
      expect(state.lastReset, fourth);
      expect(state.oldFraction, 1.0);
    });

    test('полная подмена сбрасывает таймер', () {
      final d = DateTime(2026, 1, 1);
      final state = computeWaterChangeState([WaterChangeEvent(d, 250)], 250, 30);
      expect(state.lastReset, d);
    });

    test('неупорядоченный список сортируется', () {
      final d1 = DateTime(2026, 1, 1);
      final state = computeWaterChangeState(
        [
          WaterChangeEvent(DateTime(2026, 1, 5), 25),
          WaterChangeEvent(d1, 75),
        ],
        250,
        30,
      );
      expect(state.lastReset, d1);
    });
  });

  group('дата напоминания', () {
    test('последнее действие + N дней', () {
      final last = DateTime(2026, 1, 1);
      expect(
        reminderDue(last, DateTime(2025, 1, 1), 5),
        DateTime(2026, 1, 6),
      );
    });

    test('без действий — базовая дата + N дней', () {
      final baseline = DateTime(2025, 6, 1);
      expect(reminderDue(null, baseline, 14), DateTime(2025, 6, 15));
    });
  });

  group('ближайшее срабатывание', () {
    test('срок в будущем — в день срока в заданное время', () {
      expect(
        nextReminderOccurrence(
            DateTime(2026, 1, 10), 10, 0, DateTime(2026, 1, 1, 9)),
        DateTime(2026, 1, 10, 10),
      );
    });

    test('просрочен, время сегодня ещё впереди — сегодня', () {
      expect(
        nextReminderOccurrence(
            DateTime(2026, 1, 1), 10, 0, DateTime(2026, 1, 6, 9)),
        DateTime(2026, 1, 6, 10),
      );
    });

    test('просрочен, время сегодня уже прошло — завтра', () {
      expect(
        nextReminderOccurrence(
            DateTime(2026, 1, 1), 10, 0, DateTime(2026, 1, 6, 11)),
        DateTime(2026, 1, 7, 10),
      );
    });
  });
}