import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/star_rating.dart';

import '../support/boards.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Star rating thresholds', () {
    test('baseline 1.0x boundary behavior is exact', () {
      const t = StarThresholds(
        threeStarMs: 10000,
        twoStarMs: 20000,
        oneStarMs: 30000,
        multiplier: 1.0,
      );
      expect(t.rate(0), 3);
      expect(t.rate(9999), 3);
      expect(t.rate(10000), 2);
      expect(t.rate(20000), 2);
      expect(t.rate(20001), 1);
      expect(t.rate(30000), 1);
      expect(t.rate(30001), 0);
      expect(t.rate(-1), 0);
    });

    test('thresholds are deterministic, bounded and replay-stable', () {
      final b1 = generatePuzzle(campaignSpec(1));
      final b2 = generatePuzzle(campaignSpec(1));
      final t1 = starThresholdsForBoard(b1);
      final t2 = starThresholdsForBoard(b2);
      expect(t1.multiplier, t2.multiplier);
      expect(t1.threeStarMs, t2.threeStarMs);
      expect(t1.twoStarMs, t2.twoStarMs);
      expect(t1.oneStarMs, t2.oneStarMs);
      expect(t1.multiplier, 1.0);
    });

    test('harder boards get longer thresholds, never beyond four times', () {
      final easy = starThresholdsForBoard(levelBoard(1));
      final hard = starThresholdsForBoard(levelBoard(650));
      expect(hard.multiplier, inInclusiveRange(1.0, 4.0));
      expect(hard.multiplier, greaterThan(easy.multiplier));
      expect(hard.threeStarMs, lessThan(hard.twoStarMs));
      expect(hard.twoStarMs, lessThan(hard.oneStarMs));
      expect(hard.oneStarMs, lessThanOrEqualTo(4 * baselineOneStarMs));
    });

    test('the multiplier follows the board\'s own expected time', () {
      for (final level in [5, 40, 90, 200, 450]) {
        final board = levelBoard(level);
        final expected = board.profile!.expectedSolveMs;
        final multiplier = starThresholdsForBoard(board).multiplier;
        expect(multiplier * 16000, closeTo(expected.clamp(16000, 64000), 2000));
      }
    });

    test('a hand-built board with no profile uses a size estimate', () {
      final plain = VerifiedPuzzle(Puzzle(3, [0, 8]), const [
        0,
        1,
        2,
        5,
        4,
        3,
        6,
        7,
        8,
      ]);
      final thresholds = starThresholdsForBoard(plain);
      expect(thresholds.multiplier, inInclusiveRange(1.0, 4.0));
      expect(thresholds.threeStarMs, greaterThanOrEqualTo(baselineThreeStarMs));
    });
  });
}
