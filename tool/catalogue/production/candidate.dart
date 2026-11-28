import 'dart:typed_data';

import 'package:pathwise/catalogue/bytes.dart' show hashText;
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/construct.dart';
import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/engine/difficulty.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/engine/spec.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_profile.dart';
import 'package:pathwise/logic/puzzle_random.dart';
import 'package:pathwise/logic/puzzle_solver.dart';

/// Candidates that keep the requested style and archetype and only change the
/// seed, before any other construction strategy is tried.
const primaryCandidates = 6;

PuzzleSpec _copy(
  PuzzleSpec spec, {
  required CheckpointStyle style,
  required Archetype archetype,
  required int candidate,
}) => PuzzleSpec(
  id: spec.id,
  kind: spec.kind,
  size: spec.size,
  band: spec.band,
  archetype: archetype,
  walls: spec.walls,
  ice: spec.ice,
  gate: spec.gate,
  portal: spec.portal,
  style: style,
  candidate: candidate,
);

/// The spec used for candidate number [candidate] of the level whose own spec
/// is [base].
///
/// The first [primaryCandidates] keep the level's style and archetype and
/// change only the seed. After that the candidates cycle through the other
/// checkpoint styles and the other wall archetypes that suit the same band and
/// board size. The band, the mechanics and the board size never change, so a
/// rejected candidate is never a downgrade. The sequence depends only on
/// [base] and [candidate].
PuzzleSpec candidateSpec(PuzzleSpec base, int candidate) {
  final styles = [
    base.style,
    for (final style in CheckpointStyle.values)
      if (style != base.style) style,
  ];
  final archetypes = archetypesFor(base);
  final combos = styles.length * archetypes.length;
  final slot = candidate < primaryCandidates
      ? 0
      : 1 + (candidate - primaryCandidates) % (combos - 1);
  return _copy(
    base,
    style: styles[slot % styles.length],
    archetype: archetypes[slot ~/ styles.length],
    candidate: candidate,
  );
}

int mechanicMask(PuzzleSpec spec) =>
    (spec.walls ? 1 : 0) |
    (spec.ice ? 2 : 0) |
    (spec.gate ? 4 : 0) |
    (spec.portal ? 8 : 0);

/// The mechanics of [spec] as text, such as `walls+ice` or `plain`.
String mechanicLabel(PuzzleSpec spec) {
  final parts = [
    if (spec.walls) 'walls',
    if (spec.ice) 'ice',
    if (spec.gate) 'gate',
    if (spec.portal) 'portal',
  ];
  return parts.isEmpty ? 'plain' : parts.join('+');
}

int _boardMask(Puzzle puzzle) =>
    (puzzle.walls.isNotEmpty ? 1 : 0) |
    (puzzle.iceTiles.isNotEmpty ? 2 : 0) |
    (puzzle.gate != null ? 4 : 0) |
    (puzzle.portal != null ? 8 : 0);

/// What one candidate turned out to be. It crosses isolates as plain values.
final class CandidateOutcome {
  const CandidateOutcome({
    required this.level,
    required this.candidate,
    required this.reasons,
    required this.milliseconds,
    required this.rejections,
    this.record,
    this.canonical = 0,
    this.cheap = false,
  });

  final int level;
  final int candidate;

  /// Why the candidate was rejected. Empty when it passed every intrinsic
  /// check.
  final List<String> reasons;
  final int milliseconds;
  final Map<String, int> rejections;

  /// The encoded record of a candidate that passed.
  final Uint8List? record;

  /// 64-bit hash of the board's canonical text.
  final int canonical;

  /// True when the attempt failed before the exact solver ran: walls with no
  /// route, a skeleton with too many dead ends. Such a candidate costs
  /// almost nothing, so it does not use up the level's budget.
  final bool cheap;

  bool get valid => reasons.isEmpty && record != null;

  /// The reason counted for a rejected candidate.
  String get primary => reasons.isEmpty ? 'none' : reasons.first;

  List<Object?> toMessage() => [
    level,
    candidate,
    reasons,
    milliseconds,
    rejections,
    record,
    canonical,
    cheap,
  ];

  factory CandidateOutcome.fromMessage(List<Object?> m) => CandidateOutcome(
    level: m[0]! as int,
    candidate: m[1]! as int,
    reasons: List<String>.from(m[2]! as List),
    milliseconds: m[3]! as int,
    rejections: Map<String, int>.from(m[4]! as Map),
    record: m[5] as Uint8List?,
    canonical: m[6]! as int,
    cheap: m[7]! as bool,
  );
}

/// Generates candidate [candidate] for [level] and applies every intrinsic
/// check. The result depends only on the level, the candidate number and the
/// engine sources.
///
/// A candidate passes when its solution is unique under the exact solver,
/// logic alone solves it along the same route, its mechanics and size are the
/// level's, its measured band is the level's band (unless [strictBand] is
/// false, when the generator's wider acceptance window applies), no wall, ice
/// or gate is redundant, and the game's own controller plays it and the hints
/// finish it. Global duplicates are checked later, by the coordinator.
CandidateOutcome generateCandidate(
  int level,
  int candidate, {
  bool strictBand = true,
  bool play = true,
  PuzzleSpec Function(int level)? schedule,
  GenerationStats? statsOut,
}) {
  final base = (schedule ?? campaignSpec)(level);
  final spec = candidateSpec(base, candidate);
  final stats = statsOut ?? GenerationStats();
  final watch = Stopwatch()..start();
  final reasons = <String>[];
  VerifiedPuzzle? board;
  try {
    final rng = PuzzleRandom(puzzleSeed('${spec.key}#0'));
    board = attempt(spec, rng, stats)?.board;
  } on Object {
    reasons.add('generation_error');
  }
  if (board == null && reasons.isEmpty) {
    reasons.add(
      stats.rejections.isEmpty ? 'no_board' : stats.rejections.keys.last,
    );
  }
  if (board != null) {
    reasons.addAll(
      certify(base, spec, board, strictBand: strictBand, play: play),
    );
  }
  Uint8List? record;
  var canonical = 0;
  if (board != null && reasons.isEmpty) {
    final variant = spec.archetype != base.archetype
        ? 2
        : spec.style != base.style
        ? 1
        : 0;
    final marked = VerifiedPuzzle(
      board.puzzle,
      board.solution,
      profile: board.profile!.copyWith(variant: variant),
    );
    final text = canonicalBoard(marked.puzzle);
    record = encodeLevel(marked, candidate: candidate, style: spec.style);
    // The codec is part of the certification: what is stored must decode to
    // the same board and the same route.
    final back = decodeLevel(record).board;
    if (canonicalBoard(back.puzzle) != text ||
        back.solution.join(',') != marked.solution.join(',')) {
      reasons.add('codec_mismatch');
      record = null;
    } else {
      canonical = hashText(text);
    }
  }
  watch.stop();
  return CandidateOutcome(
    level: level,
    candidate: candidate,
    reasons: reasons,
    milliseconds: watch.elapsedMilliseconds,
    rejections: stats.rejections,
    record: record,
    canonical: canonical,
    cheap: record == null && stats.solverCalls == 0,
  );
}

/// Every intrinsic check on [board], as names of the checks that failed.
List<String> certify(
  PuzzleSpec base,
  PuzzleSpec spec,
  VerifiedPuzzle board, {
  required bool strictBand,
  required bool play,
}) {
  final failures = <String>[];
  final puzzle = board.puzzle;
  final profile = board.profile;
  if (profile == null) return ['missing_profile'];
  if (profile.fallback > 0) failures.add('fallback');
  if (_boardMask(puzzle) != mechanicMask(spec)) {
    failures.add('mechanics_mismatch');
  }
  if (puzzle.size != spec.size) failures.add('size_mismatch');
  if (profile.archetype != spec.archetype) failures.add('archetype_mismatch');

  final proof = solve(puzzle, budget: 8000000);
  if (!proof.unique || proof.first!.join(',') != board.solution.join(',')) {
    failures.add('not_unique');
  }
  final logic = deduce(puzzle);
  if (!logic.solved || logic.path!.join(',') != board.solution.join(',')) {
    failures.add('not_logic_solvable');
  }

  final (low, high) = bandRange(spec.band);
  if (profile.difficulty < low - 4 ||
      profile.difficulty >= high + 3 ||
      profile.hardestTier > tierCap(spec.band)) {
    failures.add('difficulty_out_of_band');
  } else if (strictBand && profile.band != base.band) {
    failures.add('band_not_exact');
  }
  if (profile.formations.any((f) => f.relevance == Relevance.redundant)) {
    failures.add('redundant_part');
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
  return failures;
}
