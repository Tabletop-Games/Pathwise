import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/engine/difficulty.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/engine/structure.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/mechanic_tutorials.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_profile.dart';
import 'package:pathwise/logic/puzzle_solver.dart';
import 'package:pathwise/model/game_state.dart';

import '../support/boards.dart';

PuzzleSpec spec(
  String id, {
  required int size,
  required DifficultyBand band,
  required Archetype archetype,
  bool walls = false,
  bool ice = false,
  bool gate = false,
  bool portal = false,
  CheckpointStyle style = CheckpointStyle.standard,
}) => PuzzleSpec(
  id: 'test/$id',
  kind: GenerationKind.campaign,
  size: size,
  band: band,
  archetype: archetype,
  walls: walls,
  ice: ice,
  gate: gate,
  portal: portal,
  style: style,
);

void expectCertified(
  PuzzleSpec spec,
  VerifiedPuzzle board, {
  bool mayRelax = false,
}) {
  final puzzle = board.puzzle;
  final route = board.solution;
  expect(puzzle.size, spec.size);
  expect(route.length, puzzle.area);
  expect(route.toSet().length, puzzle.area);
  expect(route.first, puzzle.start);
  expect(route.last, puzzle.finish);
  expect(route.where(puzzle.checkpoints.contains), puzzle.checkpoints);

  final proof = solve(puzzle, budget: 2000000);
  expect(proof.unique, isTrue, reason: spec.id);
  expect(proof.first, route, reason: spec.id);

  final logic = deduce(puzzle);
  expect(logic.solved, isTrue, reason: '${spec.id} must not need guessing');
  expect(logic.path, route);

  final profile = board.profile!;
  expect(profile.fingerprint, canonicalBoard(puzzle));
  expect(profile.hardestTier, logic.hardestTier);
  if (!mayRelax || profile.fallback == 0) {
    expect(profile.fallback, 0, reason: spec.id);
    expect(profile.hardestTier, lessThanOrEqualTo(tierCap(spec.band)));
    final (low, high) = bandRange(spec.band);
    expect(profile.difficulty, greaterThanOrEqualTo(low - 4));
    expect(profile.difficulty, lessThan(high + 3));
  }
  expect(
    profile.formations.where((f) => f.relevance == Relevance.redundant),
    isEmpty,
  );
  final game = GameController(board);
  expect(game.begin(puzzle.start), isTrue);
  while (!game.complete) {
    final before = game.length;
    expect(game.step(route[before]), RouteEdit.advance, reason: spec.id);
  }
}

void main() {
  group('boards for every archetype are certified', () {
    final specs = [
      spec(
        'open',
        size: 5,
        band: DifficultyBand.easy,
        archetype: Archetype.openOrder,
      ),
      spec(
        'corridors',
        size: 6,
        band: DifficultyBand.advanced,
        archetype: Archetype.corridors,
        walls: true,
      ),
      spec(
        'chambers',
        size: 6,
        band: DifficultyBand.intermediate,
        archetype: Archetype.chambers,
        walls: true,
      ),
      spec(
        'bottleneck',
        size: 5,
        band: DifficultyBand.intermediate,
        archetype: Archetype.bottleneck,
        walls: true,
      ),
      spec(
        'interlock',
        size: 6,
        band: DifficultyBand.intermediate,
        archetype: Archetype.interlock,
        walls: true,
      ),
      spec(
        'ice',
        size: 5,
        band: DifficultyBand.intermediate,
        archetype: Archetype.directional,
        ice: true,
      ),
      spec(
        'gate',
        size: 5,
        band: DifficultyBand.intermediate,
        archetype: Archetype.keyed,
        gate: true,
      ),
      spec(
        'portal',
        size: 5,
        band: DifficultyBand.easy,
        archetype: Archetype.wormhole,
        portal: true,
      ),
      spec(
        'split',
        size: 6,
        band: DifficultyBand.intermediate,
        archetype: Archetype.wormhole,
        walls: true,
        portal: true,
      ),
      spec(
        'mixed',
        size: 6,
        band: DifficultyBand.advanced,
        archetype: Archetype.mixed,
        walls: true,
        ice: true,
      ),
    ];
    for (final entry in specs) {
      test(entry.id, () {
        final board = boardFor(entry);
        expectCertified(entry, board);
        final puzzle = board.puzzle;
        expect(puzzle.walls.isNotEmpty, entry.walls);
        expect(puzzle.iceTiles.isNotEmpty, entry.ice);
        expect(puzzle.gate != null, entry.gate);
        expect(puzzle.portal != null, entry.portal);
        // Mechanic cells are never checkpoints and never overlap.
        final used = [
          ...puzzle.iceTiles,
          if (puzzle.gate case (final k, final g)) ...[k, g],
          if (puzzle.portal case (final a, final b)) ...[a, b],
        ];
        expect(used.toSet().length, used.length);
        expect(used.any(puzzle.checkpoints.contains), isFalse);
      });
    }
  });

  test('walls are structural: every surviving formation matters', () {
    final board = boardFor(
      spec(
        'corridors',
        size: 6,
        band: DifficultyBand.advanced,
        archetype: Archetype.corridors,
        walls: true,
      ),
    );
    final walls = board.profile!.formations.where((f) => f.kind == 'wall');
    expect(walls, isNotEmpty);
    expect(
      walls.any(
        (f) => f.cells >= 5 || f.shape == 'stagger' || f.shape == 'partition',
      ),
      isTrue,
    );
    for (final f in walls) {
      expect(f.relevance, anyOf(Relevance.essential, Relevance.supporting));
    }
  });

  test('a split board is joined only by its portal', () {
    final board = boardFor(
      spec(
        'split',
        size: 6,
        band: DifficultyBand.intermediate,
        archetype: Archetype.wormhole,
        walls: true,
        portal: true,
      ),
    );
    final puzzle = board.puzzle;
    final (a, b) = puzzle.portal!;
    final route = board.solution;
    final i = route.indexOf(a);
    final j = route.indexOf(b);
    expect((i - j).abs(), 1, reason: 'the route takes the jump');
  });

  test('generation is deterministic and independent of earlier boards', () {
    final one = spec(
      'same',
      size: 5,
      band: DifficultyBand.intermediate,
      archetype: Archetype.corridors,
      walls: true,
    );
    final a = generatePuzzle(one);
    generatePuzzle(
      spec(
        'other',
        size: 4,
        band: DifficultyBand.easy,
        archetype: Archetype.openOrder,
      ),
    );
    final b = generatePuzzle(one);
    expect(b.puzzle.checkpoints, a.puzzle.checkpoints);
    expect(b.puzzle.walls, a.puzzle.walls);
    expect(b.solution, a.solution);
    expect(b.profile!.difficulty, a.profile!.difficulty);
    expect(b.profile!.techniques, a.profile!.techniques);
    expect(b.profile!.expectedSolveMs, a.profile!.expectedSolveMs);
    final other = generatePuzzle(
      spec(
        'same2',
        size: 5,
        band: DifficultyBand.intermediate,
        archetype: Archetype.corridors,
        walls: true,
      ),
    );
    expect(canonicalBoard(other.puzzle), isNot(canonicalBoard(a.puzzle)));
  });

  test('campaign levels carry the mechanic they introduce', () {
    final expected = {
      wallsIntro: MechanicTutorial.walls,
      iceIntro: MechanicTutorial.ice,
      gateIntro: MechanicTutorial.gate,
      portalIntro: MechanicTutorial.portal,
    };
    for (final entry in expected.entries) {
      final board = levelBoard(entry.key);
      expect(mechanicsOnBoard(board.puzzle), contains(entry.value));
      expectCertified(campaignSpec(entry.key), board);
    }
    expect(mechanicsOnBoard(levelBoard(1).puzzle), isEmpty);
  });

  test('early, boundary and very high levels are certified and repeatable', () {
    var relaxed = 0;
    for (final level in [
      1,
      2,
      12,
      36,
      150,
      500,
      1000,
      10000,
      100000,
      1000000,
    ]) {
      final board = levelBoard(level);
      expectCertified(campaignSpec(level), board, mayRelax: true);
      if (board.profile!.fallback > 0) relaxed++;
      final again = generatePuzzle(campaignSpec(level));
      expect(again.puzzle.checkpoints, board.puzzle.checkpoints);
      expect(again.solution, board.solution);
    }
    // Relaxing a spec is the exception, not the rule.
    expect(relaxed, lessThanOrEqualTo(2));
  });

  test('compatible releases keep the UTC Daily boards and seeds', () {
    const fixtures = {
      '2026-11-24': (183227339, '6|1,35,25,24,16||3,6,34||'),
      '2026-11-25': (166449720, '4|1,4,3,9,13||||'),
      '2026-11-26': (
        216782577,
        '6|1,9,10,28|851,916,981,1046,1171,1561,1631,1696,1761,1821,1826|||',
      ),
    };
    for (final entry in fixtures.entries) {
      final spec = dailySpec(entry.key);
      expect(spec.seed, entry.value.$1);
      expect(canonicalBoard(generatePuzzle(spec).puzzle), entry.value.$2);
    }
  });
  test('daily and timed boards are certified and repeatable', () {
    final specs = [
      for (final day in ['2026-11-24', '2026-11-25', '2026-11-28'])
        dailySpec(day),
      for (var index = 0; index < 8; index++)
        attackSpec('test-run/$index', index),
    ];
    for (final entry in specs) {
      final board = generatePuzzle(entry);
      expectCertified(entry, board);
      expect(generatePuzzle(entry).solution, board.solution);
    }
  });

  test(
    'timed boards stay quick to read: no tutorial mechanics, short logic',
    () {
      for (var index = 0; index < 12; index++) {
        final board = generatePuzzle(attackSpec('read/$index', index));
        final mechanics = mechanicsOnBoard(board.puzzle);
        expect(
          mechanics.where((m) => m != MechanicTutorial.walls),
          isEmpty,
          reason: 'board $index',
        );
        expect(board.profile!.hardestTier, lessThanOrEqualTo(2));
        expect(
          board.puzzle.walls.length,
          lessThanOrEqualTo(wallLimit(board.puzzle.size, DifficultyBand.easy)),
        );
      }
    },
  );

  test('requests that cannot be met are relaxed, never left uncertified', () {
    // A master board on 4×4 is out of reach, so the generator must fall back
    // and say so, and the result must still be exactly certified.
    final impossible = spec(
      'impossible',
      size: 4,
      band: DifficultyBand.master,
      archetype: Archetype.openOrder,
    );
    final stats = GenerationStats();
    final board = generatePuzzle(impossible, stats: stats);
    expect(stats.fallback, greaterThan(0));
    expect(board.profile!.fallback, stats.fallback);
    expect(solve(board.puzzle).unique, isTrue);
    expect(deduce(board.puzzle).solved, isTrue);
  });

  test('puzzle ids resolve to specs without generating anything', () {
    for (final id in [
      const PuzzleId.level(7),
      const PuzzleId.daily('2026-11-24'),
      const PuzzleId.attack('run/4'),
    ]) {
      expect(id.spec.size, id.size);
      expect(id.spec, id.spec);
    }
    const guided = PuzzleId.attack('run/3');
    expect(guided.layoutLabel, 'Guided checkpoints');
    expect(guided.spec.style, CheckpointStyle.guided);
    expect(const PuzzleId.attack('run/4').spec.style, CheckpointStyle.sparse);
    expect(const PuzzleId.attack('run/5').spec.style, CheckpointStyle.standard);
    expect(const PuzzleId.level(5).following!.key, const PuzzleId.level(6).key);
    expect(const PuzzleId.daily('2026-11-24').following, isNull);
    expect(const PuzzleId.attack('run/4').following!.key, 'attack/run/5');
  });
}
