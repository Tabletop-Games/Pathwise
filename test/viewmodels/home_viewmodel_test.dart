import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/viewmodels/home_viewmodel.dart';

void main() {
  group('Daily Challenge countdown helpers', () {
    test('formatDailyCountdown formats exact examples without seconds', () {
      expect(
        formatDailyCountdown(
          const Duration(hours: 21, minutes: 17, seconds: 42),
        ),
        'In 21h 17m',
      );
      expect(
        formatDailyCountdown(const Duration(hours: 4, minutes: 8, seconds: 59)),
        'In 4h 8m',
      );
      expect(formatDailyCountdown(const Duration(hours: 4)), 'In 4h 0m');
      expect(
        formatDailyCountdown(const Duration(minutes: 37, seconds: 15)),
        'In 37m',
      );
      expect(
        formatDailyCountdown(const Duration(minutes: 1, seconds: 30)),
        'In 1m',
      );
      expect(formatDailyCountdown(const Duration(minutes: 1)), 'In 1m');
      expect(formatDailyCountdown(const Duration(seconds: 59)), 'In <1m');
      expect(formatDailyCountdown(const Duration(seconds: 1)), 'In <1m');
      expect(formatDailyCountdown(Duration.zero), 'In <1m');
    });

    test('durationUntilNextUtcMidnight is timezone-independent and handles rollovers', () {
      final utc = DateTime.utc(2026, 12, 31, 23, 58, 30);
      expect(
        durationUntilNextUtcMidnight(utc),
        const Duration(minutes: 1, seconds: 30),
      );
      expect(nextUtcMidnight(utc), DateTime.utc(2027, 1, 1, 0, 0, 0));

      // Non-UTC local DateTime representing 2026-12-31 23:58:30 UTC.
      final local = utc.toLocal();
      expect(
        durationUntilNextUtcMidnight(local),
        const Duration(minutes: 1, seconds: 30),
      );
      expect(nextUtcMidnight(local), DateTime.utc(2027, 1, 1, 0, 0, 0));
    });

    test('delayUntilNextDailyCountdownTick aligns to minute and midnight boundaries', () {
      expect(
        delayUntilNextDailyCountdownTick(
          DateTime.utc(2026, 11, 23, 2, 42, 18, 250),
        ),
        const Duration(seconds: 41, milliseconds: 751),
      );
      expect(
        delayUntilNextDailyCountdownTick(
          DateTime.utc(2026, 11, 23, 23, 58, 0, 1),
        ),
        const Duration(minutes: 1),
      );
      expect(
        delayUntilNextDailyCountdownTick(
          DateTime.utc(2026, 11, 23, 23, 59, 25),
        ),
        const Duration(seconds: 35, milliseconds: 1),
      );
    });
  });
}
