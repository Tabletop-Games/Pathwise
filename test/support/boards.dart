import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_profile.dart';
import 'package:pathwise/logic/puzzle_random.dart';

/// A random valid board small enough for the brute-force reference solver.
/// Every mechanic can appear, and the cells they use never overlap.
Puzzle randomPuzzle(PuzzleRandom rng, {int? size}) {
  final n = size ?? (rng.chance(70) ? 3 : 4);
  final area = n * n;
  final cells = List.generate(area, (cell) => cell);
  rng.shuffle(cells);
  final clueCount = 2 + rng.nextInt(n == 3 ? 3 : 4);
  final checkpoints = cells.take(clueCount).toList();
  var rest = cells.skip(clueCount).toList();

  int? take() => rest.isEmpty ? null : rest.removeLast();

  final ice = <int>{};
  if (rng.chance(40)) {
    for (var i = 0; i < 1 + rng.nextInt(2); i++) {
      final cell = take();
      if (cell != null) ice.add(cell);
    }
  }
  (int, int)? gate;
  if (rng.chance(40)) {
    final key = take();
    final door = take();
    if (key != null && door != null) gate = (key, door);
  }
  (int, int)? portal;
  if (rng.chance(40)) {
    final a = take();
    final b = take();
    if (a != null && b != null) portal = (a, b);
  }
  final walls = <(int, int)>{};
  if (rng.chance(60)) {
    for (var i = 0; i < 1 + rng.nextInt(4); i++) {
      final a = rng.nextInt(area);
      final options = [
        if (a % n > 0) a - 1,
        if (a % n < n - 1) a + 1,
        if (a >= n) a - n,
        if (a < area - n) a + n,
      ];
      final b = rng.pick(options);
      // A wall through a portal pair would make the jump itself illegal.
      if (portal != null &&
          ((a == portal.$1 && b == portal.$2) ||
              (a == portal.$2 && b == portal.$1))) {
        continue;
      }
      walls.add(a < b ? (a, b) : (b, a));
    }
  }
  return Puzzle(
    n,
    checkpoints,
    walls: walls,
    iceTiles: ice,
    gate: gate,
    portal: portal,
  );
}

final _boards = <String, VerifiedPuzzle>{};

/// A generated board for [spec], built once per test run.
VerifiedPuzzle boardFor(PuzzleSpec spec) =>
    _boards.putIfAbsent(spec.key, () => generatePuzzle(spec));

/// A small generated board that carries the named mechanics.
VerifiedPuzzle mechanicBoard({
  bool walls = false,
  bool ice = false,
  bool gate = false,
  bool portal = false,
  int size = 5,
  DifficultyBand band = DifficultyBand.intermediate,
  String id = 'fixture',
}) => boardFor(
  PuzzleSpec(
    id: 'test/$id/${walls ? 'w' : ''}${ice ? 'i' : ''}${gate ? 'g' : ''}${portal ? 'p' : ''}',
    kind: GenerationKind.campaign,
    size: size,
    band: band,
    archetype: portal
        ? Archetype.wormhole
        : gate
        ? Archetype.keyed
        : ice
        ? Archetype.directional
        : walls
        ? Archetype.corridors
        : Archetype.openOrder,
    walls: walls,
    ice: ice,
    gate: gate,
    portal: portal,
  ),
);

/// Campaign level [level], built once per test run.
VerifiedPuzzle levelBoard(int level) => boardFor(campaignSpec(level));
