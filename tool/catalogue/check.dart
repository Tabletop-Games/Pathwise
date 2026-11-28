import '../../lib/logic/engine/construct.dart';
import '../../lib/logic/engine/deduction.dart';
import '../../lib/logic/engine/difficulty.dart';
import '../../lib/logic/engine/fingerprint.dart';
import '../../lib/logic/engine/schedule.dart';
import '../../lib/logic/engine/spec.dart';
import '../../lib/logic/game_controller.dart';
import '../../lib/logic/puzzle.dart';
import '../../lib/logic/puzzle_generator.dart';
import '../../lib/logic/puzzle_profile.dart';
import '../../lib/logic/puzzle_solver.dart';
import 'identity.dart';

int mechanicMask({
  required bool walls,
  required bool ice,
  required bool gate,
  required bool portal,
}) => (walls ? 1 : 0) | (ice ? 2 : 0) | (gate ? 4 : 0) | (portal ? 8 : 0);

String mechanicName(int mask) => mask == 0
    ? 'plain'
    : [
        if (mask & 1 != 0) 'walls',
        if (mask & 2 != 0) 'ice',
        if (mask & 4 != 0) 'gate',
        if (mask & 8 != 0) 'portal',
      ].join('+');

/// The outcome of generating and checking one campaign level. It travels
/// between isolates and into the results file as plain values.
final class LevelResult {
  LevelResult({
    required this.level,
    required this.milliseconds,
    required this.worker,
    required this.failures,
    required this.fallback,
    required this.variant,
    required this.requested,
    required this.actual,
    required this.difficulty,
    required this.hardestTier,
    required this.clues,
    required this.attempts,
    required this.solverNodes,
    required this.deduceCalls,
    required this.canonical,
    required this.raw,
    required this.digest,
    required this.rejections,
    required this.seed,
    required this.style,
    required this.bandExact,
  });

  final int level;
  final int milliseconds;
  final int worker;

  /// Names of the acceptance checks this level failed. Empty when it passed.
  final List<String> failures;
  final int fallback;
  final int variant;

  /// Requested and actual structure: band index, archetype index, size and
  /// mechanic mask.
  final ({int band, int archetype, int size, int mechanics}) requested;
  final ({int band, int archetype, int size, int mechanics}) actual;
  final double difficulty;
  final int hardestTier;
  final int clues;
  final int attempts;
  final int solverNodes;
  final int deduceCalls;

  /// Hashes of the board under all eight symmetries and as drawn, and of
  /// everything that must repeat exactly on regeneration.
  final int canonical;
  final int raw;
  final int digest;
  final Map<String, int> rejections;
  final int seed;
  final int style;

  /// Whether the measured band equals the requested one. The acceptance
  /// window is wider; this only records how often the two agree.
  final bool bandExact;

  bool get passed => failures.isEmpty;

  List<Object?> toMessage() => [
    level,
    milliseconds,
    worker,
    failures,
    fallback,
    variant,
    [requested.band, requested.archetype, requested.size, requested.mechanics],
    [actual.band, actual.archetype, actual.size, actual.mechanics],
    difficulty,
    hardestTier,
    clues,
    attempts,
    solverNodes,
    deduceCalls,
    canonical,
    raw,
    digest,
    rejections,
    seed,
    style,
    bandExact,
  ];

  factory LevelResult.fromMessage(List<Object?> m) {
    ({int band, int archetype, int size, int mechanics}) shape(Object? v) {
      final l = v! as List;
      return (
        band: l[0] as int,
        archetype: l[1] as int,
        size: l[2] as int,
        mechanics: l[3] as int,
      );
    }

    return LevelResult(
      level: m[0] as int,
      milliseconds: m[1] as int,
      worker: m[2] as int,
      failures: List<String>.from(m[3]! as List),
      fallback: m[4] as int,
      variant: m[5] as int,
      requested: shape(m[6]),
      actual: shape(m[7]),
      difficulty: m[8] as double,
      hardestTier: m[9] as int,
      clues: m[10] as int,
      attempts: m[11] as int,
      solverNodes: m[12] as int,
      deduceCalls: m[13] as int,
      canonical: m[14] as int,
      raw: m[15] as int,
      digest: m[16] as int,
      rejections: Map<String, int>.from(m[17]! as Map),
      seed: m[18] as int,
      style: m[19] as int,
      bandExact: m[20] as bool,
    );
  }
}

/// Generates the board for [level] and applies every acceptance check.
///
/// Acceptance for a level means: it generated, with a profile; it needed no
/// fallback; its solution is unique under the exact solver; logic alone solves
/// it and finds the same route; the mechanics, archetype and size are the ones
/// requested; its measured difficulty is inside the requested band's window
/// and tier limit; no wall, ice or gate is redundant; the gesture controller
/// plays the route and the hints finish it.
LevelResult checkLevel(int level, {required int worker, bool play = true}) =>
    checkSpec(campaignSpec(level), level, worker: worker, play: play);

/// [checkLevel] for any spec. [level] only labels the result.
LevelResult checkSpec(
  PuzzleSpec spec,
  int level, {
  required int worker,
  bool play = true,
}) {
  final stats = GenerationStats();
  final watch = Stopwatch()..start();
  VerifiedPuzzle? board;
  final failures = <String>[];
  try {
    board = generatePuzzle(spec, stats: stats);
  } catch (error) {
    failures.add('generation_error');
  }
  watch.stop();
  final requested = (
    band: spec.band.index,
    archetype: spec.archetype.index,
    size: spec.size,
    mechanics: mechanicMask(
      walls: spec.walls,
      ice: spec.ice,
      gate: spec.gate,
      portal: spec.portal,
    ),
  );
  if (board == null) {
    return LevelResult(
      level: level,
      milliseconds: watch.elapsedMilliseconds,
      worker: worker,
      failures: failures,
      fallback: stats.fallback,
      variant: 0,
      requested: requested,
      actual: (band: -1, archetype: -1, size: 0, mechanics: 0),
      difficulty: 0,
      hardestTier: 0,
      clues: 0,
      attempts: stats.attempts,
      solverNodes: stats.solverNodes,
      deduceCalls: stats.deduceCalls,
      canonical: 0,
      raw: 0,
      digest: 0,
      rejections: stats.rejections,
      seed: spec.seed,
      style: spec.style.index,
      bandExact: false,
    );
  }

  final puzzle = board.puzzle;
  final profile = board.profile;
  if (profile == null) failures.add('missing_profile');
  if (stats.fallback > 0 || (profile?.fallback ?? 0) > 0) {
    failures.add(stats.fallback >= 4 ? 'emergency_fallback' : 'fallback');
  }
  final actualMask = mechanicMask(
    walls: puzzle.walls.isNotEmpty,
    ice: puzzle.iceTiles.isNotEmpty,
    gate: puzzle.gate != null,
    portal: puzzle.portal != null,
  );
  if (actualMask != requested.mechanics) failures.add('mechanics_mismatch');
  if (puzzle.size != spec.size) failures.add('size_mismatch');

  final proof = solve(puzzle, budget: 8000000);
  if (!proof.unique || proof.first!.join(',') != board.solution.join(',')) {
    failures.add('not_unique');
  }
  final logic = deduce(puzzle);
  if (!logic.solved || logic.path!.join(',') != board.solution.join(',')) {
    failures.add('not_logic_solvable');
  }

  var bandExact = false;
  if (profile != null) {
    if (profile.archetype != spec.archetype && profile.variant == 0) {
      failures.add('archetype_mismatch');
    }
    final (low, high) = bandRange(spec.band);
    if (profile.difficulty < low - 4 ||
        profile.difficulty >= high + 3 ||
        profile.hardestTier > tierCap(spec.band)) {
      failures.add('difficulty_out_of_band');
    }
    bandExact = profile.band == spec.band;
    if (profile.formations.any((f) => f.relevance == Relevance.redundant)) {
      failures.add('redundant_part');
    }
  }

  if (play) {
    final game = GameController(board);
    var played = game.begin(puzzle.start);
    while (played && !game.complete) {
      final before = game.length;
      played =
          before < board.solution.length &&
          game.step(board.solution[before]) == RouteEdit.advance &&
          game.length > before;
    }
    if (!played) failures.add('route_rejected');
    final hinted = GameController(board);
    var hintsOk = true;
    while (hintsOk && !hinted.complete) {
      hintsOk =
          hinted.hint() &&
          hinted.hintCell == board.solution[hinted.length] &&
          hinted.begin(hinted.tip) &&
          hinted.step(hinted.hintCell!) == RouteEdit.advance;
      if (hintsOk) hinted.end();
    }
    if (!hintsOk) failures.add('hint_failed');
  }

  final canonical = canonicalBoard(puzzle);
  final digest = hashText(
    '$canonical|${board.solution.join(',')}|'
    '${profile?.difficulty.toStringAsFixed(6)}|${profile?.band.name}|'
    '${profile?.techniques}|${profile?.fallback}',
  );
  return LevelResult(
    level: level,
    milliseconds: watch.elapsedMilliseconds,
    worker: worker,
    failures: failures,
    fallback: profile?.fallback ?? stats.fallback,
    variant: profile?.variant ?? 0,
    requested: requested,
    actual: (
      band: profile?.band.index ?? -1,
      archetype: profile?.archetype.index ?? -1,
      size: puzzle.size,
      mechanics: actualMask,
    ),
    difficulty: profile?.difficulty ?? 0,
    hardestTier: profile?.hardestTier ?? 0,
    clues: puzzle.checkpoints.length,
    attempts: stats.attempts,
    solverNodes: stats.solverNodes,
    deduceCalls: stats.deduceCalls,
    canonical: hashText(canonical),
    raw: hashText(rawBoard(puzzle)),
    digest: digest,
    rejections: stats.rejections,
    seed: spec.seed,
    style: spec.style.index,
    bandExact: bandExact,
  );
}

/// Regenerates [level] and returns the digest of what it built.
int regenerationDigest(int level) =>
    checkLevel(level, worker: -1, play: false).digest;
