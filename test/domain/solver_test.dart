import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_random.dart';
import 'package:pathwise/logic/puzzle_solver.dart';

import '../support/boards.dart';
import '../support/reference.dart';

void main() {
  test('agrees with the reference on every 3×3 board with 3–4 checkpoints', () {
    final cells = List.generate(9, (index) => index);
    final seen = <int>{};
    void compare(List<int> checkpoints) {
      final puzzle = Puzzle(3, checkpoints);
      final expected = referenceCount(puzzle, limit: 2);
      seen.add(expected);
      final actual = solve(puzzle);
      expect(actual.count, expected, reason: checkpoints.join(' → '));
      expect(actual.unique, expected == 1);
      expect(actual.status, switch (expected) {
        0 => SolveStatus.none,
        1 => SolveStatus.unique,
        _ => SolveStatus.multiple,
      });
    }

    for (final start in cells) {
      for (final middle in cells.where((cell) => cell != start)) {
        for (final end in cells.where(
          (cell) => cell != start && cell != middle,
        )) {
          compare([start, middle, end]);
          for (final other in cells) {
            if (other != start && other != middle && other != end) {
              compare([start, middle, other, end]);
            }
          }
        }
      }
    }
    expect(seen, {0, 1, 2});
  });

  test('agrees with the reference on random boards with every mechanic', () {
    final rng = PuzzleRandom(20260101);
    final outcomes = <SolveStatus>{};
    var withIce = 0;
    var withGate = 0;
    var withPortal = 0;
    var withWalls = 0;
    for (var i = 0; i < 400; i++) {
      final puzzle = randomPuzzle(rng, size: i % 5 == 4 ? 4 : 3);
      final expected = referenceCount(puzzle, limit: 2);
      final actual = solve(puzzle, budget: 3000000);
      expect(actual.exhausted, isTrue, reason: 'board $i');
      expect(
        actual.count,
        expected,
        reason:
            'board $i: ${puzzle.size} ${puzzle.checkpoints} '
            'walls ${puzzle.walls} ice ${puzzle.iceTiles} '
            'gate ${puzzle.gate} portal ${puzzle.portal}',
      );
      outcomes.add(actual.status);
      if (puzzle.iceTiles.isNotEmpty) withIce++;
      if (puzzle.gate != null) withGate++;
      if (puzzle.portal != null) withPortal++;
      if (puzzle.walls.isNotEmpty) withWalls++;
      final route = actual.first;
      if (route != null) {
        expect(route.first, puzzle.start);
        expect(route.last, puzzle.finish);
        expect(route.toSet().length, puzzle.area);
      }
    }
    expect(outcomes, containsAll([SolveStatus.none, SolveStatus.unique]));
    expect(withIce, greaterThan(40));
    expect(withGate, greaterThan(40));
    expect(withPortal, greaterThan(40));
    expect(withWalls, greaterThan(100));
  });

  test(
    'parity pruning stays sound when a portal joins cells of one colour',
    () {
      // Cells 0 and 2 have the same colour, so a route that jumps between them
      // breaks the usual alternation of colours.
      final puzzle = Puzzle(3, [4, 8], portal: (0, 2));
      final expected = referenceCount(puzzle, limit: 5);
      final actual = solve(puzzle, limit: 5);
      expect(actual.count, expected);
    },
  );

  test('an incomplete search is never a certificate', () {
    final puzzle = Puzzle(3, [0, 8]);
    expect(solve(puzzle, budget: 0).status, SolveStatus.inconclusive);
    expect(solve(puzzle, budget: 0).exhausted, isFalse);
    final unique = Puzzle(4, [1, 13]);
    expect(solve(unique).unique, isTrue);
    expect(solve(unique, budget: 2).status, SolveStatus.inconclusive);
    expect(solve(unique, budget: 2).unique, isFalse);
  });

  test('can continue from a partial route and refutes wrong prefixes', () {
    final puzzle = Puzzle(4, [1, 13]);
    final proof = solve(puzzle);
    final route = proof.first!;
    final prefix = route.take(6).toList();
    final resumed = solve(puzzle, prefix: prefix);
    expect(resumed.unique, isTrue);
    expect(resumed.first, route);
    final wrong = [
      route.first,
      ...[
        for (final cell in puzzle.movesFrom(route.first))
          if (cell != route[1]) cell,
      ].take(1),
    ];
    final refuted = solve(puzzle, prefix: wrong);
    expect(refuted.status, SolveStatus.none);
    expect(refuted.deepest, greaterThanOrEqualTo(2));
    expect(solve(puzzle, prefix: [route.first, route.first]).count, 0);
  });

  test('the random route finder is repeatable and returns valid routes', () {
    final puzzle = Puzzle(5, [0, 24], walls: [(6, 7), (11, 12)]);
    final a = findRoute(puzzle, PuzzleRandom(7));
    final b = findRoute(puzzle, PuzzleRandom(7));
    final c = findRoute(puzzle, PuzzleRandom(8));
    expect(a, isNotNull);
    expect(a, b);
    expect(c, isNotNull);
    expect(a!.toSet().length, 25);
    expect(solve(puzzle, prefix: a).count, greaterThan(0));
    expect(findRoute(Puzzle(3, [0, 1]), PuzzleRandom(1)), isNull);
  });
}
