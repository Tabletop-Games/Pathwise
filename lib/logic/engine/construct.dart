import 'dart:math' as math;

import '../puzzle.dart';
import '../puzzle_profile.dart';
import '../puzzle_random.dart';
import '../puzzle_solver.dart';
import 'deduction.dart';
import 'difficulty.dart';
import 'fingerprint.dart';
import 'spec.dart';
import 'structure.dart';

/// Deterministic counters for one generation call. Nothing here is a clock.
final class GenerationStats {
  int attempts = 0;
  int accepted = 0;
  int solverCalls = 0;
  int solverNodes = 0;
  int deduceCalls = 0;
  int fallback = 0;
  final Map<String, int> rejections = {};

  /// Propagation budget for lookahead inside trial removals; set per band.
  int trialBudget = 700;

  /// The difficulty of every candidate at the logic frontier, accepted or not.
  final List<double> frontier = [];

  /// Milliseconds spent per phase. Reported by tools only: no decision
  /// depends on it.
  final Map<String, int> phases = {};
  final Stopwatch _watch = Stopwatch();
  String? _phase;

  void phase(String name) {
    final current = _phase;
    if (current != null) {
      phases.update(
        current,
        (ms) => ms + _watch.elapsedMilliseconds,
        ifAbsent: () => _watch.elapsedMilliseconds,
      );
    }
    _phase = name;
    _watch
      ..reset()
      ..start();
  }

  void reject(String reason) =>
      rejections.update(reason, (n) => n + 1, ifAbsent: () => 1);
}

/// A board that passed every quality gate, with its ranking score.
final class Accepted {
  const Accepted(this.board, this.quality);
  final VerifiedPuzzle board;
  final double quality;
}

/// The mutable working copy of a board during construction.
final class _Board {
  _Board(this.n);

  _Board.copy(_Board other)
    : n = other.n,
      gate = other.gate,
      portal = other.portal,
      route = other.route,
      index = other.index {
    formations.addAll(other.formations);
    ice.addAll(other.ice);
    clues.addAll(other.clues);
  }

  final int n;
  final List<Formation> formations = [];
  final Set<int> ice = {};
  (int, int)? gate;
  (int, int)? portal;
  List<int> route = [];
  final Set<int> clues = {};
  Map<int, int> index = {};

  Set<Wall> get walls => {for (final f in formations) ...f.edges};

  Set<int> get mechanicCells => {
    ...ice,
    if (gate case (final key, final door)) ...[key, door],
    if (portal case (final a, final b)) ...[a, b],
  };

  void setRoute(List<int> cells) {
    route = cells;
    index = {for (final (i, cell) in cells.indexed) cell: i};
    clues
      ..clear()
      ..add(cells.first)
      ..add(cells.last);
  }

  Puzzle puzzle() => Puzzle(
    n,
    [
      for (final cell in route)
        if (clues.contains(cell)) cell,
    ],
    walls: walls,
    gate: gate,
    portal: portal,
    iceTiles: ice,
  );

  List<int> freeCells() {
    final blocked = mechanicCells;
    return [
      for (final cell in route)
        if (!clues.contains(cell) && !blocked.contains(cell)) cell,
    ];
  }
}

bool _same(List<int>? a, List<int>? b) {
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Set<int> _edgeKeys(List<int> route) => {
  for (var i = 0; i + 1 < route.length; i++)
    route[i] < route[i + 1]
        ? route[i] * 64 + route[i + 1]
        : route[i + 1] * 64 + route[i],
};

bool _adjacent(int n, int a, int b) =>
    (a - b).abs() == n || ((a - b).abs() == 1 && a ~/ n == b ~/ n);

int _color(int n, int cell) => (cell % n + cell ~/ n) & 1;

bool _parityAllows(int n, int start, int finish, bool portal) {
  if (portal) return true;
  final area = n * n;
  return area.isEven
      ? _color(n, start) != _color(n, finish)
      : _color(n, start) == 0 && _color(n, finish) == 0;
}

/// Start and finish cells whose colours allow a route through every cell.
/// Cells with a single open side can only be an end of the route, so they are
/// chosen first. Returns null when the walls make a route impossible.
(int, int)? _chooseEnds(Puzzle probe, PuzzleRandom rng) {
  final n = probe.size;
  final area = n * n;
  final portal = probe.portal != null;
  final forced = <int>[];
  for (var cell = 0; cell < area; cell++) {
    final open = probe.movesFrom(cell).where((m) => !probe.isWalled(cell, m));
    final degree = open.length;
    if (degree == 0) return null;
    if (degree == 1) forced.add(cell);
  }
  if (forced.length > 2) return null;
  if (forced.length == 2) {
    final pair = rng.chance(50)
        ? (forced[0], forced[1])
        : (forced[1], forced[0]);
    return _parityAllows(n, pair.$1, pair.$2, portal) ? pair : null;
  }
  final options = <(int, int)>[];
  // Without a dead end to fix the route's ends, pick a first end that has a
  // partner: on a board of odd area both ends must be on the same colour.
  final firsts = forced.isEmpty
      ? [
          rng.pick([
            for (var cell = 0; cell < area; cell++)
              if (area.isEven || portal || _color(n, cell) == 0) cell,
          ]),
        ]
      : forced;
  for (final first in firsts) {
    for (var other = 0; other < area; other++) {
      if (other != first && _parityAllows(n, first, other, portal)) {
        options.add(rng.chance(50) ? (first, other) : (other, first));
      }
    }
  }
  return options.isEmpty ? null : rng.pick(options);
}

/// Two cells far enough apart that jumping between them changes the order in
/// which regions are visited. When the walls split the board in two, the pair
/// straddles the split.
(int, int)? _choosePortal(int n, Set<Wall> walls, PuzzleRandom rng) {
  final probe = Puzzle(n, [0, n * n - 1], walls: walls);
  final area = n * n;
  List<int> distanceFrom(int source) {
    final dist = List<int>.filled(area, -1);
    dist[source] = 0;
    final queue = [source];
    for (var head = 0; head < queue.length; head++) {
      final cell = queue[head];
      for (final next in probe.neighbors[cell]) {
        if (probe.isWalled(cell, next) || dist[next] != -1) continue;
        dist[next] = dist[cell] + 1;
        queue.add(next);
      }
    }
    return dist;
  }

  final first = distanceFrom(0);
  final split = first.contains(-1);
  final options = <(int, int)>[];
  final wanted = math.max(3, n - 2);
  for (var a = 0; a < area; a++) {
    if (split && first[a] == -1) continue;
    final dist = distanceFrom(a);
    for (var b = 0; b < area; b++) {
      if (split ? dist[b] == -1 : (b > a && dist[b] >= wanted)) {
        options.add((a, b));
      }
    }
  }
  if (options.isEmpty) return null;
  return rng.pick(options);
}

/// Adds the checkpoint on the route where the alternative route disagrees
/// most with it.
bool _clueFromAlternative(_Board b, List<int> alt, PuzzleRandom rng) {
  final altIndex = {for (final (i, cell) in alt.indexed) cell: i};
  final scored = <(int, int)>[
    for (final cell in b.freeCells())
      ((b.index[cell]! - (altIndex[cell] ?? 0)).abs(), cell),
  ]..sort((x, y) => y.$1.compareTo(x.$1));
  if (scored.isEmpty) return false;
  final top = math.min(3, scored.length);
  b.clues.add(scored[rng.nextInt(top)].$2);
  return true;
}

/// Adds a checkpoint in the middle of the longest stretch of route without
/// one, so clues spread along the whole route.
bool _clueSpread(_Board b, PuzzleRandom rng) {
  final indexes = [for (final cell in b.clues) b.index[cell]!]..sort();
  var from = 0;
  var widest = 0;
  for (var i = 0; i + 1 < indexes.length; i++) {
    final gap = indexes[i + 1] - indexes[i];
    if (gap > widest) {
      widest = gap;
      from = indexes[i];
    }
  }
  if (widest < 2) return false;
  final blocked = b.mechanicCells;
  final options = [
    for (var i = from + 1; i < from + widest; i++)
      if (!blocked.contains(b.route[i]) &&
          (i - from) * 3 >= widest &&
          (from + widest - i) * 3 >= widest)
        b.route[i],
  ];
  if (options.isEmpty) return false;
  b.clues.add(rng.pick(options));
  return true;
}

/// The fewest checkpoints a board of this kind should keep. Open boards teach
/// checkpoint order, so they keep enough numbers for order to matter.
int _clueFloor(PuzzleSpec spec) {
  if (spec.archetype != Archetype.openOrder) return 3;
  return switch (spec.band) {
    DifficultyBand.beginner => spec.size + 2,
    DifficultyBand.easy => spec.size + 1,
    _ => spec.size,
  };
}

/// Adds the checkpoint next to the most undecided edges.
bool _clueFromUnknowns(_Board b, List<(int, int)> unknown, PuzzleRandom rng) {
  final counts = <int, int>{};
  for (final (u, v) in unknown) {
    counts.update(u, (n) => n + 1, ifAbsent: () => 1);
    counts.update(v, (n) => n + 1, ifAbsent: () => 1);
  }
  final scored = <(int, int)>[
    for (final cell in b.freeCells()) (counts[cell] ?? 0, cell),
  ]..sort((x, y) => y.$1.compareTo(x.$1));
  if (scored.isEmpty) return false;
  final best = scored.first.$1;
  final ties = [
    for (final entry in scored)
      if (entry.$1 == best) entry.$2,
  ];
  b.clues.add(rng.pick(ties));
  return true;
}

/// Makes a cell icy where the alternative route turns but the route goes
/// straight.
bool _iceFromAlternative(
  _Board b,
  List<int> alt,
  PuzzleRandom rng,
  DifficultyBand band,
) {
  final limit = switch (band) {
    DifficultyBand.beginner || DifficultyBand.easy => 2,
    DifficultyBand.intermediate => 3,
    _ => 5,
  };
  if (b.ice.length >= limit) return false;
  final n = b.n;
  final altIndex = {for (final (i, cell) in alt.indexed) cell: i};
  final options = <int>[];
  for (final cell in b.freeCells()) {
    final i = b.index[cell]!;
    final j = altIndex[cell];
    if (i < 1 || i + 1 >= b.route.length || j == null) continue;
    if (j < 1 || j + 1 >= alt.length) continue;
    final before = b.route[i - 1];
    final after = b.route[i + 1];
    if (!_adjacent(n, before, cell) ||
        !_adjacent(n, cell, after) ||
        cell - before != after - cell) {
      continue;
    }
    final straightInAlt =
        _adjacent(n, alt[j - 1], cell) &&
        _adjacent(n, cell, alt[j + 1]) &&
        cell - alt[j - 1] == alt[j + 1] - cell;
    if (!straightInAlt) options.add(cell);
  }
  if (options.isEmpty) return false;
  // Cells beside a wall count double: ice next to a barrier decides which way
  // a route can come through.
  final walls = b.walls;
  final weighted = [
    for (final cell in options) ...[
      cell,
      if (walls.any((w) => w.$1 == cell || w.$2 == cell)) cell,
    ],
  ];
  final pick = rng.pick(weighted);
  b.ice.add(pick);
  // Sometimes extend into a short slide along the route.
  if (rng.chance(45)) {
    final i = b.index[pick]!;
    for (final j in [i + 1, i - 1]) {
      if (b.ice.length >= limit || j < 1 || j + 1 >= b.route.length) continue;
      final cell = b.route[j];
      if (!options.contains(cell)) continue;
      b.ice.add(cell);
      break;
    }
  }
  return true;
}

/// Adds a key and gate whose order the alternative route would break.
bool _gateFromAlternative(_Board b, List<int> alt, PuzzleRandom rng) {
  if (b.gate != null) return false;
  final altIndex = {for (final (i, cell) in alt.indexed) cell: i};
  final free = b.freeCells();
  final options = <(int, int)>[];
  final minimum = math.max(3, b.route.length ~/ 6);
  for (final key in free) {
    for (final door in free) {
      final i = b.index[key]!;
      final j = b.index[door]!;
      if (j - i < minimum) continue;
      final ai = altIndex[key];
      final aj = altIndex[door];
      if (ai == null || aj == null || ai < aj) continue;
      options.add((key, door));
    }
  }
  if (options.isEmpty) return false;
  b.gate = rng.pick(options);
  return true;
}

/// Adds a wall formation that blocks the alternative route and leaves the
/// certified route alone.
bool _wallsFromAlternative(
  _Board b,
  List<int> alt,
  PuzzleRandom rng,
  DifficultyBand band,
) {
  final limit = wallLimit(b.n, band);
  final current = b.walls;
  if (current.length >= limit || b.formations.length >= 4) return false;
  final routeEdges = _edgeKeys(b.route);
  final altEdges = _edgeKeys(alt);
  Formation? best;
  var bestScore = 0;
  for (var draw = 0; draw < 48; draw++) {
    final formation = draw % 6 == 0
        ? _stripFormation(rng, b.n)
        : randomFormation(rng, b.n, maxEdges: 7);
    if (formation == null) continue;
    final keys = [for (final (a, c) in formation.edges) a * 64 + c];
    if (keys.any(routeEdges.contains)) continue;
    final kills = keys.where(altEdges.contains).length;
    if (kills == 0) continue;
    final union = {...current, ...formation.edges};
    if (union.length > limit || union.length == current.length) continue;
    if (!staysConnected(b.n, union)) continue;
    final score = kills * 4 + formation.edges.length + rng.nextInt(3);
    if (score > bestScore) {
      best = formation;
      bestScore = score;
    }
  }
  if (best == null) return false;
  b.formations.add(best);
  return true;
}

Formation? _stripFormation(PuzzleRandom rng, int n) =>
    buildSkeleton(Archetype.corridors, n, rng, DifficultyBand.easy).firstOrNull;

/// Relative weights for how to remove alternative solutions, by archetype.
({int clue, int wall, int ice, int gate}) _weights(PuzzleSpec spec) {
  var clue = 40;
  var wall = spec.walls ? 40 : 0;
  var ice = spec.ice ? 30 : 0;
  var gate = spec.gate ? 30 : 0;
  switch (spec.archetype) {
    case Archetype.openOrder:
      clue = 100;
    case Archetype.corridors:
    case Archetype.chambers:
    case Archetype.bottleneck:
    case Archetype.interlock:
      wall += 20;
    case Archetype.directional:
      ice += 35;
    case Archetype.keyed:
      gate += 35;
    case Archetype.wormhole:
      clue += 15;
    case Archetype.mixed:
      break;
  }
  return (clue: clue, wall: wall, ice: ice, gate: gate);
}

/// The next kind of constraint to add: a missing required mechanic first,
/// then a weighted draw.
String _chooseKiller(PuzzleSpec spec, _Board b, int round, PuzzleRandom rng) {
  final missing = <String>[if (spec.walls && b.formations.isEmpty) 'wall'];
  if (missing.isNotEmpty && round >= 1 && rng.chance(75)) {
    return rng.pick(missing);
  }
  // Ice and gates are inserted later, at the logic frontier, where they can
  // be made essential. Here they would only be removed again.
  final w = _weights(spec);
  final total = w.clue + w.wall;
  return rng.nextInt(total) < w.wall ? 'wall' : 'clue';
}

/// How much a mechanic part matters to the finished board.
Relevance _relevance(
  Puzzle without,
  List<int> route,
  DeductionResult baseline,
  int cap,
  GenerationStats stats,
) {
  stats.solverCalls++;
  final proof = solve(without, budget: 80000);
  stats.solverNodes += proof.nodes;
  if (!proof.unique || !_same(proof.first, route)) return Relevance.essential;
  stats.deduceCalls++;
  final logic = deduce(
    without,
    maxTier: cap,
    trace: false,
    deepBudget: stats.trialBudget,
  );
  if (!logic.solved) return Relevance.supporting;
  if (logic.hardestTier > baseline.hardestTier ||
      logicDifficulty(logic) >= logicDifficulty(baseline) + 1) {
    return Relevance.supporting;
  }
  return Relevance.redundant;
}

/// Propagation budget for the second-level lookahead during trial removals.
/// Harder bands may remove more checkpoints when the solver looks deeper.
int _trialBudgetFor(DifficultyBand band) => switch (band) {
  DifficultyBand.advanced => 1200,
  DifficultyBand.expert => 1800,
  DifficultyBand.master => 2600,
  _ => 700,
};

/// Builds one candidate board. Returns null, after recording why, when any
/// gate fails.
Accepted? attempt(PuzzleSpec spec, PuzzleRandom rng, GenerationStats stats) {
  final n = spec.size;
  final cap = tierCap(spec.band);
  stats.trialBudget = _trialBudgetFor(spec.band);
  final b = _Board(n);
  stats.phase('skeleton');
  if (spec.walls) {
    b.formations.addAll(buildSkeleton(spec.archetype, n, rng, spec.band));
  }
  if (spec.portal) {
    b.portal = _choosePortal(n, b.walls, rng);
    if (b.portal == null) {
      stats.reject('no_portal_site');
      return null;
    }
  }

  stats.phase('route');
  List<int>? route;
  final probe = Puzzle(n, [0, n * n - 1], walls: b.walls, portal: b.portal);
  for (var tries = 0; tries < 4 && route == null; tries++) {
    final ends = _chooseEnds(probe, rng);
    if (ends == null) {
      stats.reject('skeleton_infeasible');
      return null;
    }
    if (b.portal case (final p, final q)) {
      if (ends.$1 == p || ends.$1 == q || ends.$2 == p || ends.$2 == q) {
        continue;
      }
    }
    final base = Puzzle(
      n,
      [ends.$1, ends.$2],
      walls: b.walls,
      portal: b.portal,
    );
    route = findRoute(base, rng, budget: 5000);
  }
  if (route == null) {
    stats.reject('no_route');
    return null;
  }
  b.setRoute(route);

  stats.phase('unique');
  var unique = false;
  for (var round = 0; round < 70 && !unique; round++) {
    final puzzle = b.puzzle();
    stats.solverCalls++;
    final result = solve(puzzle, budget: 60000);
    stats.solverNodes += result.nodes;
    if (result.status == SolveStatus.none) {
      stats.reject('route_lost');
      return null;
    }
    if (result.unique) {
      unique = true;
      break;
    }
    if (result.status == SolveStatus.inconclusive) {
      if (!_clueFromUnknowns(b, const [], rng)) break;
      continue;
    }
    final alt = _same(result.first, route) ? result.second : result.first;
    if (alt == null) break;
    var applied = false;
    switch (_chooseKiller(spec, b, round, rng)) {
      case 'wall':
        applied = _wallsFromAlternative(b, alt, rng, spec.band);
      case 'ice':
        applied = _iceFromAlternative(b, alt, rng, spec.band);
      case 'gate':
        applied = _gateFromAlternative(b, alt, rng);
    }
    if (!applied && !_clueFromAlternative(b, alt, rng)) break;
  }
  if (!unique) {
    stats.reject('not_unique');
    return null;
  }

  stats.phase('growth');
  final floor = _clueFloor(spec);
  while (b.clues.length < floor && _clueSpread(b, rng)) {}

  // Add checkpoints until logic alone can solve the board.
  var solved = false;
  for (var round = 0; round < 40; round++) {
    stats.deduceCalls++;
    final logic = deduce(b.puzzle(), maxTier: math.min(cap, 2), trace: false);
    if (logic.inconsistent) {
      stats.reject('inconsistent');
      return null;
    }
    if (logic.solved) {
      solved = true;
      break;
    }
    if (!_clueFromUnknowns(b, logic.unknownEdges, rng)) break;
  }
  if (!solved) {
    stats.reject('not_logic_solvable');
    return null;
  }

  stats.phase('frontier');
  // Strip checkpoints down to the logic frontier: the fewest clues from which
  // logic alone still solves the board. Parts that matter are judged there.
  final removed = <int>[];
  _pruneToFrontier(b, cap, floor, rng, stats, removed);

  // Ice and gates go in at the frontier: take a clue away, let the exact
  // solver show the route that now competes, and add the constraint that
  // removes it. The mechanic is essential from the start.
  if ((spec.ice && b.ice.isEmpty) || (spec.gate && b.gate == null)) {
    stats.phase('mechanics');
    if (!_insertMechanics(spec, b, cap, rng, stats)) {
      stats.reject('mechanic_not_placed');
      return null;
    }
    _pruneToFrontier(b, cap, floor, rng, stats, removed);
  }

  stats.phase('relevance');
  // Drop mechanic parts that do not change how the board is solved.
  stats.deduceCalls++;
  var full = deduce(
    b.puzzle(),
    maxTier: cap,
    trace: false,
    deepBudget: stats.trialBudget,
  );
  if (!full.solved) {
    stats.reject('lost_logic');
    return null;
  }
  _dropRedundant(b, route, full, cap, stats);

  // Give clues back until the board is no harder than its style allows.
  final (low, high) = bandRange(spec.band);
  final fraction = switch (spec.style) {
    CheckpointStyle.guided => 0.15,
    CheckpointStyle.standard => 0.55,
    CheckpointStyle.sparse => 0.9,
  };
  final ceiling = low + (math.min(high, 100) - low) * fraction;
  stats.deduceCalls++;
  full = deduce(
    b.puzzle(),
    maxTier: cap,
    trace: false,
    deepBudget: stats.trialBudget,
  );
  // The band is judged on the whole difficulty: the deductions plus what the
  // walk adds (traps, decisions). Stopping on the deductions alone left the
  // finished board above the band by exactly that bonus.
  double judged(DeductionResult result) => math.min(
    100.0,
    logicDifficulty(result) + walkBonus(analyzeWalk(b.puzzle(), b.route)),
  );
  var current = judged(full);
  while (current > ceiling && removed.isNotEmpty) {
    final cell = removed.removeLast();
    // A cell that now holds an ice tile, a key, a gate or a portal end cannot
    // also be a checkpoint.
    if (b.mechanicCells.contains(cell)) continue;
    b.clues.add(cell);
    stats.deduceCalls++;
    final easier = deduce(
      b.puzzle(),
      maxTier: cap,
      trace: false,
      deepBudget: stats.trialBudget,
    );
    // More clues can make a gate or an ice cell pointless. Leave that clue
    // out and try the next one rather than lose what the spec asked for.
    if (!_requiredPartsMatter(spec, b, route, easier, cap, stats)) {
      b.clues.remove(cell);
      continue;
    }
    full = easier;
    current = judged(full);
  }
  if (!full.solved) {
    stats.reject('lost_logic');
    return null;
  }
  stats.frontier.add(current);
  if (current < low - 4) {
    stats.reject('band_low');
    return null;
  }
  if (!_hasStructure(spec, b)) {
    stats.reject('no_structure');
    return null;
  }

  // Judge every part against the finished board. A part that has become
  // redundant once the clues came back is removed, and the rest are judged
  // again.
  var reports = <FormationReport>[];
  for (var pass = 0; pass < 3; pass++) {
    stats.deduceCalls++;
    full = deduce(
      b.puzzle(),
      maxTier: cap,
      trace: false,
      deepBudget: stats.trialBudget,
    );
    reports = <FormationReport>[];
    var dropped = false;
    for (final formation in List.of(b.formations)) {
      final without = _Board.copy(b)..formations.remove(formation);
      final relevance = _relevance(without.puzzle(), route, full, cap, stats);
      if (relevance == Relevance.redundant) {
        b.formations.remove(formation);
        dropped = true;
        break;
      }
      reports.add(
        FormationReport(
          kind: 'wall',
          shape: formation.kind,
          cells: formation.edges.length,
          relevance: relevance,
        ),
      );
    }
    if (!dropped) {
      for (final cell in b.ice.toList()) {
        final without = _Board.copy(b)..ice.remove(cell);
        final relevance = _relevance(without.puzzle(), route, full, cap, stats);
        if (relevance == Relevance.redundant) {
          b.ice.remove(cell);
          dropped = true;
          break;
        }
        reports.add(
          FormationReport(kind: 'ice', cells: 1, relevance: relevance),
        );
      }
    }
    if (!dropped && b.gate != null) {
      final without = _Board.copy(b)..gate = null;
      final relevance = _relevance(without.puzzle(), route, full, cap, stats);
      if (relevance == Relevance.redundant) {
        b.gate = null;
        dropped = true;
      } else {
        reports.add(
          FormationReport(kind: 'gate', cells: 2, relevance: relevance),
        );
      }
    }
    if (!dropped) break;
    if (pass == 2) {
      stats.reject('redundant');
      return null;
    }
  }
  if ((spec.walls && b.formations.isEmpty) ||
      (spec.ice && b.ice.isEmpty) ||
      (spec.gate && b.gate == null) ||
      !_hasStructure(spec, b)) {
    stats.reject('mechanic_irrelevant');
    return null;
  }
  if (b.portal != null) {
    reports.add(
      const FormationReport(
        kind: 'portal',
        cells: 2,
        relevance: Relevance.essential,
      ),
    );
  }
  stats.phase('finish');
  return _finish(spec, b, stats, reports);
}

/// Removes checkpoints, one at a time, while the exact solver still finds a
/// single solution and logic still solves the board. Removed cells go to
/// [removed] so they can be given back.
void _pruneToFrontier(
  _Board b,
  int cap,
  int floor,
  PuzzleRandom rng,
  GenerationStats stats,
  List<int> removed,
) {
  final candidates = [
    for (final cell in b.route)
      if (b.clues.contains(cell) &&
          cell != b.route.first &&
          cell != b.route.last)
        cell,
  ];
  rng.shuffle(candidates);
  for (final cell in candidates) {
    if (b.clues.length <= floor) break;
    b.clues.remove(cell);
    // The exact search rejects most removals in a few nodes; only boards
    // that stay unique are worth the cost of solving by logic.
    final puzzle = b.puzzle();
    stats.solverCalls++;
    final proof = solve(puzzle, budget: 40000);
    stats.solverNodes += proof.nodes;
    var keep = !proof.unique;
    if (!keep) {
      stats.deduceCalls++;
      keep = !deduce(
        puzzle,
        maxTier: cap,
        trace: false,
        deepBudget: stats.trialBudget,
      ).solved;
    }
    if (keep) {
      b.clues.add(cell);
    } else {
      removed.add(cell);
    }
  }
}

/// Adds the ice and the gate a spec asks for, each in place of a checkpoint.
/// Returns false when no checkpoint can be traded for the mechanic.
bool _insertMechanics(
  PuzzleSpec spec,
  _Board b,
  int cap,
  PuzzleRandom rng,
  GenerationStats stats,
) {
  final iceTarget = switch (spec.band) {
    DifficultyBand.beginner || DifficultyBand.easy => 1,
    DifficultyBand.intermediate => 2,
    _ => 3,
  };
  bool place(String kind) {
    final cells = [
      for (final cell in b.route)
        if (b.clues.contains(cell) &&
            cell != b.route.first &&
            cell != b.route.last)
          cell,
    ];
    rng.shuffle(cells);
    for (final cell in cells.take(10)) {
      b.clues.remove(cell);
      stats.solverCalls++;
      final result = solve(b.puzzle(), budget: 60000);
      stats.solverNodes += result.nodes;
      if (result.status == SolveStatus.multiple) {
        final alt = _same(result.first, b.route) ? result.second : result.first;
        final before = {...b.ice};
        final applied =
            alt != null &&
            (kind == 'gate'
                ? _gateFromAlternative(b, alt, rng)
                : _iceFromAlternative(b, alt, rng, spec.band));
        if (applied) {
          final puzzle = b.puzzle();
          stats.solverCalls++;
          final proof = solve(puzzle, budget: 60000);
          stats.solverNodes += proof.nodes;
          stats.deduceCalls++;
          if (proof.unique &&
              _same(proof.first, b.route) &&
              deduce(puzzle, maxTier: cap, trace: false).solved) {
            return true;
          }
          if (kind == 'gate') {
            b.gate = null;
          } else {
            b.ice
              ..clear()
              ..addAll(before);
          }
        }
      }
      b.clues.add(cell);
    }
    return false;
  }

  if (spec.gate && b.gate == null && !place('gate')) return false;
  if (spec.ice && b.ice.isEmpty && !place('ice')) return false;
  while (spec.ice && b.ice.length < iceTarget && place('ice')) {}
  return true;
}

/// Whether the mechanics the spec asks for still change how [board] is
/// solved. A gate must matter; at least one ice cell must matter.
bool _requiredPartsMatter(
  PuzzleSpec spec,
  _Board b,
  List<int> route,
  DeductionResult solved,
  int cap,
  GenerationStats stats,
) {
  if (spec.gate && b.gate != null) {
    final without = _Board.copy(b)..gate = null;
    if (_relevance(without.puzzle(), route, solved, cap, stats) ==
        Relevance.redundant) {
      return false;
    }
  }
  if (spec.ice && b.ice.isNotEmpty) {
    var any = false;
    for (final cell in b.ice) {
      final without = _Board.copy(b)..ice.remove(cell);
      if (_relevance(without.puzzle(), route, solved, cap, stats) !=
          Relevance.redundant) {
        any = true;
        break;
      }
    }
    if (!any) return false;
  }
  return true;
}

/// Removes every wall formation, ice cell or gate whose absence leaves the
/// board as easy to solve as before. Repeats because each removal can change
/// what the others contribute.
void _dropRedundant(
  _Board b,
  List<int> route,
  DeductionResult full,
  int cap,
  GenerationStats stats,
) {
  var changed = true;
  var baseline = full;
  while (changed) {
    changed = false;
    for (final formation in List.of(b.formations)) {
      final without = _Board.copy(b)..formations.remove(formation);
      if (_relevance(without.puzzle(), route, baseline, cap, stats) ==
          Relevance.redundant) {
        b.formations.remove(formation);
        changed = true;
      }
    }
    for (final cell in b.ice.toList()) {
      final without = _Board.copy(b)..ice.remove(cell);
      if (_relevance(without.puzzle(), route, baseline, cap, stats) ==
          Relevance.redundant) {
        b.ice.remove(cell);
        changed = true;
      }
    }
    if (b.gate != null) {
      final without = _Board.copy(b)..gate = null;
      if (_relevance(without.puzzle(), route, baseline, cap, stats) ==
          Relevance.redundant) {
        b.gate = null;
        changed = true;
      }
    }
    if (changed) {
      stats.deduceCalls++;
      baseline = deduce(
        b.puzzle(),
        maxTier: cap,
        trace: false,
        deepBudget: stats.trialBudget,
      );
    }
  }
}

/// Whether the walls that survived still express the archetype.
bool _hasStructure(PuzzleSpec spec, _Board b) {
  final big = [
    for (final f in b.formations)
      if (f.edges.length >= math.max(4, b.n - 1) ||
          const {'chamber', 'partition', 'stagger'}.contains(f.kind))
        f,
  ];
  return switch (spec.archetype) {
    Archetype.corridors ||
    Archetype.chambers ||
    Archetype.bottleneck => big.isNotEmpty,
    Archetype.interlock => b.formations.length >= 2 && big.isNotEmpty,
    _ => true,
  };
}

Accepted? _finish(
  PuzzleSpec spec,
  _Board b,
  GenerationStats stats,
  List<FormationReport> reports,
) {
  final puzzle = b.puzzle();
  stats.solverCalls++;
  final proof = solve(puzzle, budget: 600000);
  stats.solverNodes += proof.nodes;
  if (!proof.unique || !_same(proof.first, b.route)) {
    stats.reject('final_not_unique');
    return null;
  }
  stats.deduceCalls++;
  final logic = deduce(puzzle, trace: false);
  if (!logic.solved || logic.hardestTier > tierCap(spec.band)) {
    stats.reject('final_not_logic');
    return null;
  }
  final walk = analyzeWalk(puzzle, b.route);
  final difficulty = math.min(100.0, logicDifficulty(logic) + walkBonus(walk));
  final (low, high) = bandRange(spec.band);
  if (difficulty < low - 3 || difficulty >= high + 3) {
    stats.reject('band_${difficulty < low ? 'low' : 'high'}');
    return null;
  }
  final redundant = reports.where((r) => r.relevance == Relevance.redundant);
  if (redundant.isNotEmpty) {
    stats.reject('redundant');
    return null;
  }
  final maxForced = switch (spec.band) {
    DifficultyBand.beginner => 0.95,
    DifficultyBand.easy => 0.9,
    DifficultyBand.intermediate => 0.82,
    _ => 0.74,
  };
  if (walk.forcedMoveRatio > maxForced) {
    stats.reject('trivial_walk');
    return null;
  }
  final profile = PuzzleProfile(
    band: bandFor(difficulty),
    archetype: spec.archetype,
    difficulty: difficulty,
    hardestTier: logic.hardestTier,
    techniques: logic.techniques,
    deductionSteps: logic.deductionCount,
    chainDepth: logic.depth,
    forcedMoveRatio: walk.forcedMoveRatio,
    trapCount: walk.trapCount,
    trapDepth: walk.trapDepth,
    solverNodes: proof.nodes,
    formations: reports,
    fingerprint: canonicalBoard(puzzle),
    expectedSolveMs: expectedSolveMs(puzzle, logic, walk),
  );
  final centre = (low + math.min(high, 100)) / 2;
  final richness =
      reports.where((r) => r.relevance == Relevance.essential).length * 2.0 +
      reports.length +
      walk.trapDepth * 0.5;
  final quality = richness - (difficulty - centre).abs() * 0.15;
  return Accepted(VerifiedPuzzle(puzzle, b.route, profile: profile), quality);
}
