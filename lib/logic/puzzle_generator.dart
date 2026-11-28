import 'engine/construct.dart';
import 'engine/schedule.dart';
import 'engine/spec.dart';
import 'puzzle.dart';
import 'puzzle_profile.dart';
import 'puzzle_random.dart';
import 'puzzle_solver.dart';

export 'engine/construct.dart' show GenerationStats;
export 'engine/spec.dart';
export 'puzzle_random.dart' show puzzleSeed;

/// Builds the certified board for [spec].
///
/// Generation is deterministic: it depends only on [spec], never on the
/// clock, the device or the order in which boards are requested. Every
/// budget is a count of attempts or search nodes. A board is returned only
/// after the exact solver has proved its solution unique and logic alone has
/// solved it. When the spec's own attempts are used up, the spec is relaxed
/// step by step and the board's profile records the [PuzzleProfile.fallback]
/// level.
VerifiedPuzzle generatePuzzle(PuzzleSpec spec, {GenerationStats? stats}) {
  final tally = stats ?? GenerationStats();
  try {
    return _generate(spec, tally);
  } finally {
    tally.phase('done');
  }
}

VerifiedPuzzle _generate(PuzzleSpec spec, GenerationStats tally) {
  final budget = switch (spec.kind) {
    GenerationKind.attack => 14,
    _ => 36,
  };
  final wanted = spec.kind == GenerationKind.attack ? 1 : 2;
  final asked = _search(spec, budget, wanted, tally);
  if (asked != null) return asked;

  // Same band, same mechanics, same size: another checkpoint style, then
  // another structure. These are not downgrades, and the profile says which
  // one was used.
  var variant = 0;
  for (final style in CheckpointStyle.values) {
    if (style == spec.style) continue;
    variant++;
    final board = _search(_with(spec, style: style), 18, 1, tally);
    if (board != null) return _marked(board, variant);
  }
  for (final archetype in archetypesFor(spec).skip(1).take(3)) {
    variant++;
    final board = _search(_with(spec, archetype: archetype), 18, 1, tally);
    if (board != null) return _marked(board, variant);
  }

  // Last, make the request easier, and record it.
  for (var level = 1; level <= 3; level++) {
    final board = _search(_relax(spec, level), 12, wanted, tally);
    if (board == null) continue;
    tally.fallback = level;
    return VerifiedPuzzle(
      board.puzzle,
      board.solution,
      profile: board.profile?.copyWith(fallback: level),
    );
  }
  tally.fallback = 4;
  return _lastResort(spec);
}

VerifiedPuzzle _marked(VerifiedPuzzle board, int variant) => VerifiedPuzzle(
  board.puzzle,
  board.solution,
  profile: board.profile?.copyWith(variant: variant),
);

PuzzleSpec _with(
  PuzzleSpec spec, {
  CheckpointStyle? style,
  Archetype? archetype,
}) => PuzzleSpec(
  id: spec.id,
  kind: spec.kind,
  size: spec.size,
  band: spec.band,
  archetype: archetype ?? spec.archetype,
  walls: spec.walls,
  ice: spec.ice,
  gate: spec.gate,
  portal: spec.portal,
  style: style ?? spec.style,
  candidate: spec.candidate,
);

VerifiedPuzzle? _search(
  PuzzleSpec spec,
  int attempts,
  int wanted,
  GenerationStats stats,
) {
  Accepted? best;
  var found = 0;
  var spent = 0;
  // An attempt that fails before the solver runs (walls with no route, a
  // skeleton with too many dead ends) costs almost nothing, so it does not use
  // up the budget. The cap keeps the loop finite.
  for (var index = 0; index < attempts * 8 && spent < attempts; index++) {
    stats.attempts++;
    final rng = PuzzleRandom(puzzleSeed('${spec.key}#$index'));
    final before = stats.solverCalls;
    final candidate = attempt(spec, rng, stats);
    if (stats.solverCalls != before) spent++;
    if (candidate == null) continue;
    stats.accepted++;
    found++;
    if (best == null || candidate.quality > best.quality) best = candidate;
    if (found >= wanted) break;
  }
  return best?.board;
}

DifficultyBand _lower(DifficultyBand band, int steps) {
  final index = band.index - steps;
  return DifficultyBand.values[index < 0 ? 0 : index];
}

PuzzleSpec _relax(PuzzleSpec spec, int level) => switch (level) {
  0 => spec,
  1 => PuzzleSpec(
    id: spec.id,
    kind: spec.kind,
    size: spec.size,
    band: _lower(spec.band, 1),
    archetype: spec.archetype,
    walls: spec.walls,
    ice: spec.ice,
    gate: spec.gate,
    portal: spec.portal,
    style: CheckpointStyle.guided,
    candidate: spec.candidate,
  ),
  2 => PuzzleSpec(
    id: spec.id,
    kind: spec.kind,
    size: spec.size,
    band: _lower(spec.band, 2),
    archetype: spec.archetype,
    walls: spec.walls,
    ice: spec.ice,
    gate: spec.gate,
    portal: spec.portal,
    style: CheckpointStyle.guided,
    candidate: spec.candidate,
  ),
  _ => PuzzleSpec(
    id: spec.id,
    kind: spec.kind,
    size: spec.size,
    // The easiest band an open board of this size can reach.
    band: switch (spec.size) {
      <= 5 => DifficultyBand.easy,
      6 => DifficultyBand.intermediate,
      _ => DifficultyBand.advanced,
    },
    archetype: Archetype.openOrder,
    style: CheckpointStyle.guided,
    candidate: spec.candidate,
  ),
};

/// A board certified by construction: every cell is a checkpoint, so only
/// one route exists. It is never meant to be seen and is counted when it is.
VerifiedPuzzle _lastResort(PuzzleSpec spec) {
  final n = spec.size;
  final route = [
    for (var row = 0; row < n; row++)
      for (var column = 0; column < n; column++)
        row * n + (row.isEven ? column : n - column - 1),
  ];
  final puzzle = Puzzle(n, route);
  final proof = solve(puzzle);
  if (!proof.unique) throw StateError('Could not certify this puzzle');
  return VerifiedPuzzle(puzzle, route);
}
