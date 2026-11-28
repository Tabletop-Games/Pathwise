import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/engine/hint_explainer.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_random.dart';
import 'package:pathwise/logic/puzzle_solver.dart';

import '../support/boards.dart';
import '../support/reference.dart';

void main() {
  hintTests();
  test('every technique has a tier, a name and a plain explanation', () {
    expect(techniqueTiers.keys.toSet(), techniqueText.keys.toSet());
    for (final entry in techniqueTiers.entries) {
      expect(entry.value, inInclusiveRange(1, 3));
      expect(techniqueText[entry.key], isNotEmpty);
      expect(entry.key, matches(RegExp(r'^[a-z_]+$')));
    }
  });

  test('a small board is solved by propagation alone and says how', () {
    final puzzle = Puzzle(2, [0, 1]);
    final result = deduce(puzzle);
    expect(result.solved, isTrue);
    expect(result.path, [0, 2, 3, 1]);
    expect(result.hardestTier, 1);
    expect(result.unknownEdges, isEmpty);
    expect(result.steps, isNotEmpty);
    for (final step in result.steps) {
      expect(step.tier, techniqueTiers[step.technique]);
      expect(step.explanation, techniqueText[step.technique]);
      expect(step.depth, greaterThanOrEqualTo(0));
    }
  });

  test('corners with one way through are forced on the first layer', () {
    final result = deduce(Puzzle(4, [5, 10]));
    final first = result.steps.where((s) => s.depth == 1);
    expect(first.where((s) => s.technique == 'forced_degree'), isNotEmpty);
    expect(
      first.every((s) => s.inRoute || s.technique != 'forced_degree'),
      isTrue,
    );
    expect(
      first.where((s) => s.technique == 'forced_degree').map((s) => s.cell),
      containsAll([0, 3, 12, 15]),
    );
  });

  test('ice is crossed in a straight line', () {
    // The wall on the left of the middle cell rules out passing across it, so
    // the route must run up and down through the ice.
    final puzzle = Puzzle(3, [0, 8], iceTiles: [4], walls: [(3, 4)]);
    final result = deduce(puzzle);
    final ice = result.steps.where((s) => s.technique == 'ice_straight');
    expect(ice, isNotEmpty);
    expect(ice.every((s) => s.cell == 4), isTrue);
    final taken = {
      for (final s in ice)
        if (s.inRoute) {s.from, s.to}.difference({4}).single,
    };
    expect(taken, {1, 7});
  });

  test('a portal pair is a given link and is the first thing known', () {
    final puzzle = Puzzle(4, [0, 15], portal: (1, 14));
    final result = deduce(puzzle);
    final link = result.steps.first;
    expect(link.technique, 'portal_link');
    expect({link.from, link.to}, {1, 14});
    expect(link.inRoute, isTrue);
    expect(link.depth, 0);
  });

  test('assuming a move and following it can decide an edge', () {
    // Find a small board that logic solves only with lookahead.
    final rng = PuzzleRandom(99);
    var seenLookahead = false;
    for (var i = 0; i < 300 && !seenLookahead; i++) {
      final puzzle = randomPuzzle(rng, size: 4);
      if (referenceCount(puzzle, limit: 2) != 1) continue;
      final result = deduce(puzzle);
      if (result.solved && result.hardestTier >= 2) {
        seenLookahead = true;
        expect(
          result.techniques.keys.any((t) => t.startsWith('probe_')),
          isTrue,
        );
      }
    }
    expect(seenLookahead, isTrue);
  });

  test('logic is sound: it never contradicts a board that has a solution', () {
    final rng = PuzzleRandom(4242);
    var solved = 0;
    var stuck = 0;
    for (var i = 0; i < 500; i++) {
      final puzzle = randomPuzzle(rng, size: i % 4 == 3 ? 4 : 3);
      final count = referenceCount(puzzle, limit: 2);
      final result = deduce(puzzle);
      if (count == 0) {
        // Nothing to find. Logic may or may not notice, but it must not
        // invent a route.
        expect(result.path, isNull, reason: 'board $i has no route');
        continue;
      }
      expect(result.inconsistent, isFalse, reason: 'board $i is solvable');
      if (result.solved) {
        solved++;
        expect(count, 1, reason: 'logic solved an ambiguous board $i');
        final proof = solve(puzzle);
        expect(result.path, proof.first, reason: 'board $i');
      } else {
        stuck++;
        expect(result.unknownEdges, isNotEmpty);
      }
    }
    expect(solved, greaterThan(20));
    expect(stuck, greaterThan(10));
  });

  test('it does not guess: an ambiguous board stays unsolved', () {
    final puzzle = Puzzle(4, [0, 15]);
    expect(solve(puzzle).unique, isFalse);
    final result = deduce(puzzle);
    expect(result.solved, isFalse);
    expect(result.path, isNull);
    expect(result.unknownEdges, isNotEmpty);
  });

  test('lower tiers stop earlier than higher ones', () {
    final board = levelBoard(70);
    final puzzle = board.puzzle;
    final full = deduce(puzzle);
    expect(full.solved, isTrue);
    final basic = deduce(puzzle, maxTier: 1);
    if (full.hardestTier > 1) {
      expect(basic.solved, isFalse);
      expect(basic.hardestTier, lessThanOrEqualTo(1));
    }
    expect(full.path, board.solution);
  });

  test('the trace is reproducible', () {
    final puzzle = levelBoard(40).puzzle;
    final a = deduce(puzzle);
    final b = deduce(puzzle);
    expect(
      [
        for (final s in a.steps)
          '${s.technique}:${s.from}-${s.to}:${s.inRoute}',
      ],
      [
        for (final s in b.steps)
          '${s.technique}:${s.from}-${s.to}:${s.inRoute}',
      ],
    );
    expect(a.depth, b.depth);
  });
}

void hintTests() {
  test('every move of a certified board can be explained from the board', () {
    for (final level in [3, 40, 70]) {
      final board = levelBoard(level);
      final puzzle = board.puzzle;
      var explained = 0;
      var total = 0;
      for (var length = 1; length < board.solution.length; length++) {
        final route = board.solution.take(length).toList();
        // Moves inside an ice slide or a portal jump are forced by the rules.
        if (length > 1 &&
            puzzle.forcedNext(route[length - 2], route.last) != null) {
          continue;
        }
        total++;
        final hint = explainNextMove(puzzle, board.solution, route);
        if (hint == null) continue;
        explained++;
        expect(hint.from, route.last);
        expect(hint.to, board.solution[length]);
        expect(techniqueText, contains(hint.technique));
        expect(hint.text, techniqueText[hint.technique]);
      }
      expect(explained, total, reason: 'level $level');
    }
  });

  test('a route that left the solution gets no explanation', () {
    final board = levelBoard(3);
    final wrong = [...board.solution.take(2).toList().reversed];
    expect(explainNextMove(board.puzzle, board.solution, wrong), isNull);
    expect(
      explainNextMove(board.puzzle, board.solution, board.solution),
      isNull,
    );
  });
}
