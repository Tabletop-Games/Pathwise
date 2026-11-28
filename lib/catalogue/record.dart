import 'dart:typed_data';

import '../logic/engine/fingerprint.dart';
import '../logic/engine/spec.dart';
import '../logic/puzzle.dart';
import '../logic/puzzle_profile.dart';
import 'bytes.dart';

/// A decoded catalogue record: the certified board plus how it was produced.
final class DecodedLevel {
  const DecodedLevel({
    required this.board,
    required this.candidate,
    required this.style,
    required this.identity,
  });

  final VerifiedPuzzle board;

  /// The production candidate index that was accepted for this level. Together
  /// with the level number and the engine identity in the pack header it
  /// reproduces the board.
  final int candidate;

  /// The checkpoint style the accepted candidate used.
  final CheckpointStyle style;

  /// The low 32 bits of the hash of the board's canonical text. It is checked
  /// against the decoded board, so a codec fault cannot go unnoticed.
  final int identity;
}

/// Largest values the record fields can hold.
const maxCandidate = 4095;

/// Bit layout of one record, least significant bit first within each field:
///
/// ```
/// size-2:3  checkpoints-2:6  walls:7  ice:6  gate:1  portal:1
/// band:3  archetype:4  tier:2  variant:2  style:2  candidate:12
/// difficulty*10:10  steps:10  chain:8  forced*1000:10  traps:7
/// trapDepth:5  expectedSolveMs:20  identity:32
/// walls: 7 bits each (edge index, ascending)
/// ice: 6 bits each (cell, ascending)
/// gate: key:6 gate:6        portal: a:6 b:6
/// route: 2 bits per step the rules do not force
/// checkpoints: 6 bits each, route position, middle ones only
/// ```
///
/// Records are padded to whole bytes. Ice and portal steps are not stored:
/// the rules force them, and the decoder replays them through
/// [Puzzle.forcedNext], the same function the game uses.
Uint8List encodeLevel(
  VerifiedPuzzle board, {
  required int candidate,
  required CheckpointStyle style,
}) {
  final puzzle = board.puzzle;
  final profile = board.profile;
  if (profile == null) {
    throw ArgumentError('Only boards with a profile can be catalogued');
  }
  if (candidate < 0 || candidate > maxCandidate) {
    throw RangeError.value(candidate, 'candidate');
  }
  final n = puzzle.size;
  final area = puzzle.area;
  final route = board.solution;
  if (route.length != area ||
      route.first != puzzle.start ||
      route.last != puzzle.finish ||
      route.toSet().length != area) {
    throw ArgumentError('The solution is not a route through every cell');
  }
  final edges = [for (final wall in puzzle.walls) _edgeIndex(n, wall)]..sort();
  if (edges.toSet().length != edges.length || edges.length > 127) {
    throw ArgumentError('Unsupported wall set');
  }
  final ice = puzzle.iceTiles.toList()..sort();

  final out = BitWriter()
    ..write(n - 2, 3)
    ..write(puzzle.checkpoints.length - 2, 6)
    ..write(edges.length, 7)
    ..write(ice.length, 6)
    ..writeFlag(puzzle.gate != null)
    ..writeFlag(puzzle.portal != null)
    ..write(profile.band.index, 3)
    ..write(profile.archetype.index, 4)
    ..write(profile.hardestTier.clamp(0, 3), 2)
    ..write(profile.variant.clamp(0, 3), 2)
    ..write(style.index, 2)
    ..write(candidate, 12)
    ..write((profile.difficulty * 10).round().clamp(0, 1023), 10)
    ..write(profile.deductionSteps.clamp(0, 1023), 10)
    ..write(profile.chainDepth.clamp(0, 255), 8)
    ..write((profile.forcedMoveRatio * 1000).round().clamp(0, 1023), 10)
    ..write(profile.trapCount.clamp(0, 127), 7)
    ..write(profile.trapDepth.clamp(0, 31), 5)
    ..write(profile.expectedSolveMs.clamp(0, 0xFFFFF), 20)
    ..write(hashText(canonicalBoard(puzzle)) & 0xFFFFFFFF, 32);
  for (final edge in edges) {
    out.write(edge, 7);
  }
  for (final cell in ice) {
    out.write(cell, 6);
  }
  final gate = puzzle.gate;
  if (gate != null) {
    out
      ..write(gate.$1, 6)
      ..write(gate.$2, 6);
  }
  final portal = puzzle.portal;
  if (portal != null) {
    out
      ..write(portal.$1, 6)
      ..write(portal.$2, 6);
  }

  out.write(route.first, 6);
  for (var i = 1; i < area; i++) {
    final from = route[i - 1];
    final to = route[i];
    final forced = puzzle.forcedNext(i >= 2 ? route[i - 2] : null, from);
    if (forced != null) {
      if (forced != to) {
        throw ArgumentError('Step $i breaks a forced move');
      }
      continue;
    }
    out.write(_directionOf(n, from, to), 2);
  }

  var last = 0;
  for (final cell
      in puzzle.checkpoints.skip(1).take(puzzle.checkpoints.length - 2)) {
    final position = route.indexOf(cell);
    if (position <= last || position >= area - 1) {
      throw ArgumentError('Checkpoints are not in route order');
    }
    out.write(position, 6);
    last = position;
  }
  return out.takeBytes();
}

/// Decodes and checks one record. Throws [CatalogueFormatException] when the
/// bytes do not describe a playable, self-consistent board.
DecodedLevel decodeLevel(Uint8List bytes) {
  final r = BitReader(bytes);
  final n = r.read(3) + 2;
  final checkpointCount = r.read(6) + 2;
  final wallCount = r.read(7);
  final iceCount = r.read(6);
  final hasGate = r.readFlag();
  final hasPortal = r.readFlag();
  final bandIndex = r.read(3);
  final archetypeIndex = r.read(4);
  final tier = r.read(2);
  final variant = r.read(2);
  final styleIndex = r.read(2);
  final candidate = r.read(12);
  final difficulty = r.read(10);
  final steps = r.read(10);
  final chain = r.read(8);
  final forced = r.read(10);
  final traps = r.read(7);
  final trapDepth = r.read(5);
  final expected = r.read(20);
  final identity = r.read(32);

  if (n > 7 ||
      bandIndex >= DifficultyBand.values.length ||
      archetypeIndex >= Archetype.values.length ||
      styleIndex >= CheckpointStyle.values.length) {
    throw const CatalogueFormatException('Record fields are out of range');
  }
  final area = n * n;
  final edgeCount = 2 * n * (n - 1);
  final walls = <(int, int)>[];
  var previousEdge = -1;
  for (var i = 0; i < wallCount; i++) {
    final edge = r.read(7);
    if (edge >= edgeCount || edge <= previousEdge) {
      throw const CatalogueFormatException('Bad wall edge');
    }
    previousEdge = edge;
    walls.add(_edgeCells(n, edge));
  }
  final ice = <int>[];
  var previousCell = -1;
  for (var i = 0; i < iceCount; i++) {
    final cell = r.read(6);
    if (cell >= area || cell <= previousCell) {
      throw const CatalogueFormatException('Bad ice cell');
    }
    previousCell = cell;
    ice.add(cell);
  }
  (int, int)? gate;
  if (hasGate) {
    gate = (r.read(6), r.read(6));
    if (gate.$1 >= area || gate.$2 >= area || gate.$1 == gate.$2) {
      throw const CatalogueFormatException('Bad gate');
    }
  }
  (int, int)? portal;
  if (hasPortal) {
    portal = (r.read(6), r.read(6));
    if (portal.$1 >= area || portal.$2 >= area || portal.$1 == portal.$2) {
      throw const CatalogueFormatException('Bad portal');
    }
  }

  // The route is replayed on a scratch board that has the mechanics but not
  // the checkpoints, because forced steps depend only on ice and portals.
  final scratch = Puzzle(
    n,
    const [0, 1],
    walls: walls,
    iceTiles: ice,
    gate: gate,
    portal: portal,
  );
  final route = <int>[r.read(6)];
  final seen = <int>{route.first};
  if (route.first >= area) {
    throw const CatalogueFormatException('Bad route start');
  }
  for (var i = 1; i < area; i++) {
    final from = route[i - 1];
    final forcedCell = scratch.forcedNext(i >= 2 ? route[i - 2] : null, from);
    final int to;
    if (forcedCell != null) {
      to = forcedCell;
    } else {
      to = _step(n, from, r.read(2));
    }
    if (to < 0 || to >= area || !seen.add(to)) {
      throw const CatalogueFormatException('The route is not a valid walk');
    }
    route.add(to);
  }

  final checkpoints = <int>[route.first];
  var last = 0;
  for (var i = 0; i < checkpointCount - 2; i++) {
    final position = r.read(6);
    if (position <= last || position >= area - 1) {
      throw const CatalogueFormatException('Bad checkpoint position');
    }
    last = position;
    checkpoints.add(route[position]);
  }
  checkpoints.add(route.last);

  final Puzzle puzzle;
  try {
    puzzle = Puzzle(
      n,
      checkpoints,
      walls: walls,
      iceTiles: ice,
      gate: gate,
      portal: portal,
    );
  } on ArgumentError {
    throw const CatalogueFormatException('Board is not valid');
  }
  _checkRoute(puzzle, route);

  final canonical = canonicalBoard(puzzle);
  if (hashText(canonical) & 0xFFFFFFFF != identity) {
    throw const CatalogueFormatException('Board identity does not match');
  }
  final profile = PuzzleProfile(
    band: DifficultyBand.values[bandIndex],
    archetype: Archetype.values[archetypeIndex],
    difficulty: difficulty / 10,
    hardestTier: tier,
    techniques: const {},
    deductionSteps: steps,
    chainDepth: chain,
    forcedMoveRatio: forced / 1000,
    trapCount: traps,
    trapDepth: trapDepth,
    solverNodes: 0,
    formations: const [],
    fingerprint: canonical,
    expectedSolveMs: expected,
    variant: variant,
  );
  return DecodedLevel(
    board: VerifiedPuzzle(puzzle, route, profile: profile),
    candidate: candidate,
    style: CheckpointStyle.values[styleIndex],
    identity: identity,
  );
}

/// Replays [route] through the game's own move rules.
void _checkRoute(Puzzle puzzle, List<int> route) {
  final visited = <int>{route.first};
  var checkpoint = 2;
  for (var i = 1; i < route.length; i++) {
    final next = route[i];
    final rejection = puzzle.rejectionFor(
      route[i - 1],
      next,
      i,
      checkpoint,
      previous: i >= 2 ? route[i - 2] : null,
      hasVisited: visited.contains,
    );
    if (rejection != null) {
      throw CatalogueFormatException(
        'The stored route breaks a rule (${rejection.name}) at step $i',
      );
    }
    visited.add(next);
    if (puzzle.numbers[next] == checkpoint) checkpoint++;
  }
}

int _edgeIndex(int n, (int, int) wall) {
  final a = wall.$1 < wall.$2 ? wall.$1 : wall.$2;
  final b = wall.$1 < wall.$2 ? wall.$2 : wall.$1;
  if (b == a + 1 && a % n != n - 1) return (a ~/ n) * (n - 1) + a % n;
  if (b == a + n) return n * (n - 1) + a;
  throw ArgumentError('A wall must lie between two neighbouring cells');
}

(int, int) _edgeCells(int n, int edge) {
  final horizontal = n * (n - 1);
  if (edge < horizontal) {
    final a = (edge ~/ (n - 1)) * n + edge % (n - 1);
    return (a, a + 1);
  }
  final a = edge - horizontal;
  return (a, a + n);
}

int _directionOf(int n, int from, int to) {
  final delta = to - from;
  if (delta == -n) return 0;
  if (delta == -1 && from % n != 0) return 1;
  if (delta == 1 && from % n != n - 1) return 2;
  if (delta == n) return 3;
  throw ArgumentError('A free step must move to a neighbouring cell');
}

/// The cell one step from [from] in direction [code] (0 up, 1 left, 2 right,
/// 3 down), or -1 when that leaves the grid.
int _step(int n, int from, int code) => switch (code) {
  0 => from >= n ? from - n : -1,
  1 => from % n != 0 ? from - 1 : -1,
  2 => from % n != n - 1 ? from + 1 : -1,
  _ => from + n < n * n ? from + n : -1,
};
