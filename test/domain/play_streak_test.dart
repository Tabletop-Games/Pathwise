import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/play_streak.dart';
import 'package:pathwise/viewmodels/statistics_viewmodel.dart';

import '../support/fixtures.dart';

void main() {
  test('freezes bridge missed days without incrementing the streak', () {
    final streak = PlayStreak({});
    expect(streak.qualify('2026-10-31'), true);
    streak.freezes = 2;
    expect(streak.qualify('2026-11-03'), true);
    expect(streak.freezes, 0);
    expect(streak.count, 2);
    expect(streak.days['2026-11-01'], 'protected');
    expect(streak.days['2026-11-02'], 'protected');
    final restored = PlayStreak(streak.toJson());
    expect(restored.qualify('2026-11-03'), false);
    expect(restored.qualify('2026-11-02'), false);
    restored.reconcile('2026-11-07');
    expect(restored.count, 0);
    restored.freezes++;
    expect(restored.qualify('2026-11-07'), true);
    expect(restored.count, 1);
    expect(restored.longest, 2);
    expect(restored.freezes, 1);
  });

  test('recovery requires every missed day and today in order', () {
    final streak = PlayStreak({});
    expect(streak.qualify('2026-11-23'), isTrue);
    expect(streak.qualify('2026-11-24'), isTrue);
    streak.reconcile('2026-11-26');
    expect(streak.recoveryNext('2026-11-26'), '2026-11-25');
    expect(streak.completeRecovery('2026-11-26', '2026-11-26'), isEmpty);
    expect(streak.completeRecovery('2026-11-25', '2026-11-26'), isEmpty);
    expect(streak.count, 2);
    final resumed = PlayStreak(streak.toJson());
    expect(resumed.recoveryNext('2026-11-26'), '2026-11-26');
    expect(resumed.completeRecovery('2026-11-26', '2026-11-26'), [
      '2026-11-25',
      '2026-11-26',
    ]);
    expect(resumed.count, 3);
    expect(resumed.days['2026-11-25'], 'recovered');
    expect(resumed.completeRecovery('2026-11-26', '2026-11-26'), isEmpty);
  });

  test('freeze days protect continuity without advancing the reward tier', () {
    final streak = PlayStreak({});
    for (var day = 20; day <= 24; day++) {
      expect(streak.qualify('2026-11-$day'), isTrue);
    }
    streak.freezes = 1;
    streak.reconcile('2026-11-26');
    expect(streak.days['2026-11-25'], 'protected');
    expect(streak.count, 5);
    expect(streak.recoveryStart, isNull);
    expect(streak.qualify('2026-11-26'), isTrue);
    expect(streak.count, 6);
  });

  test('recovered missed days do not add to the streak after a freeze', () {
    final streak = PlayStreak({});
    expect(streak.qualify('2026-11-23'), isTrue); // Monday
    streak.freezes = 1;
    expect(streak.qualify('2026-11-25'), isTrue); // Wednesday
    expect(streak.days['2026-11-24'], 'protected');
    streak.reconcile('2026-11-28'); // Saturday
    expect(streak.completeRecovery('2026-11-26', '2026-11-28'), isEmpty);
    expect(streak.completeRecovery('2026-11-27', '2026-11-28'), isEmpty);
    expect(streak.count, 2);
    expect(streak.completeRecovery('2026-11-28', '2026-11-28'), hasLength(3));
    expect(streak.count, 3);
    expect(streak.longest, 3);
    expect(streak.days['2026-11-26'], 'recovered');
    expect(streak.days['2026-11-27'], 'recovered');
    expect(streak.days['2026-11-28'], 'played');
    expect(PlayStreak(streak.toJson()).count, 3);
  });

  test('recovery deadline includes Friday but expires Saturday', () {
    final friday = PlayStreak({});
    friday.qualify('2026-11-24');
    friday.reconcile('2026-11-27');
    expect(friday.recoveryNext('2026-11-27'), '2026-11-25');
    expect(friday.completeRecovery('2026-11-25', '2026-11-27'), isEmpty);
    expect(friday.completeRecovery('2026-11-26', '2026-11-27'), isEmpty);
    expect(friday.completeRecovery('2026-11-27', '2026-11-27'), hasLength(3));
    expect(friday.count, 2);
    final saturday = PlayStreak({});
    saturday.qualify('2026-11-24');
    saturday.reconcile('2026-11-28');
    expect(saturday.recoveryStart, isNull);
    expect(saturday.count, 0);
  });

  test('a freeze bought during recovery protects the next missed day and extends the deadline', () {
    final streak = PlayStreak({});
    streak.qualify('2026-12-05'); // Saturday
    streak.reconcile('2026-12-08'); // Tuesday: Sunday and Monday missed
    expect(streak.recoveryNext('2026-12-08'), '2026-12-06');
    streak.freezes++;
    final restored = PlayStreak(streak.toJson());
    restored.reconcile('2026-12-09'); // Wednesday
    expect(restored.count, 1);
    expect(restored.freezes, 0);
    expect(restored.days['2026-12-08'], 'protected');
    expect(restored.recoveryDeadline, '2026-12-09');
    expect(restored.recoveryNext('2026-12-09'), '2026-12-06');
    expect(restored.completeRecovery('2026-12-06', '2026-12-09'), isEmpty);
    expect(restored.completeRecovery('2026-12-07', '2026-12-09'), isEmpty);
    expect(restored.recoveryNext('2026-12-09'), '2026-12-09');
    expect(restored.completeRecovery('2026-12-09', '2026-12-09'), hasLength(3));
    expect(restored.count, 2);
    expect(restored.days['2026-12-08'], 'protected');
    expect(restored.days['2026-12-06'], 'recovered');
  });

  test('longestPlayStreak is never less than current play streak', () {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'playStreak': {
          'count': 2,
          'longest': 2,
          'freezes': 0,
          'lastEarned': '2026-11-27',
          'checkedThrough': '2026-11-27',
        },
      },
      today: () => DateTime(2026, 11, 27),
    );
    final summary = StatisticsSummary.fromModel(model);
    expect(summary.dayStreak, 2);
    expect(summary.longestPlayStreak, 2);
    expect(summary.dailyStreak, 0);
    expect(summary.longestStreak, 0);
    model.dispose();
  });
}
