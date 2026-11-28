import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/engine/difficulty.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_solver.dart';

/// Measures boards with one set of tools so two generators can be compared.
///
/// Boards from the previous generator arrive as JSON lines (see the workflow
/// that exports them); boards from this generator are built for the same level
/// numbers. Every board is judged by the current rules, the current solver and
/// the logic engine, so the numbers are comparable and none of them is the
/// old generator's own opinion of its boards.
///
///     dart run tool/compare_generators.dart old-boards.jsonl
void main(List<String> args) {
  final old = <_Entry>[];
  for (final line in File(args[0]).readAsLinesSync()) {
    if (!line.startsWith('{')) continue;
    final data = jsonDecode(line) as Map<String, dynamic>;
    List<int> ints(Object? value) => [for (final v in value! as List) v as int];
    final size = data['size'] as int;
    final portal = data['portal'] as List?;
    final gate = data['gate'] as List?;
    final puzzle = Puzzle(
      size,
      ints(data['checkpoints']),
      walls: [for (final w in data['walls'] as List) (ints(w)[0], ints(w)[1])],
      iceTiles: ints(data['ice']),
      gate: gate == null ? null : (gate[0] as int, gate[1] as int),
      portal: portal == null ? null : (portal[0] as int, portal[1] as int),
    );
    old.add(
      _Entry(
        data['level'] as int,
        VerifiedPuzzle(puzzle, ints(data['solution'])),
        data['ms'] as int,
      ),
    );
  }
  final fresh = <_Entry>[];
  for (final entry in old) {
    final watch = Stopwatch()..start();
    final board = generatePuzzle(campaignSpec(entry.level));
    watch.stop();
    fresh.add(_Entry(entry.level, board, watch.elapsedMilliseconds));
  }
  for (final (name, from, to) in const [
    ('levels 1-100', 1, 100),
    ('levels 101-300', 101, 300),
    ('levels 301-1000', 301, 1000),
  ]) {
    stdout.writeln('=====GROUP $name');
    for (final (label, entries) in [('old', old), ('new', fresh)]) {
      final group = [
        for (final e in entries)
          if (e.level >= from && e.level <= to) e,
      ];
      _summarise(label, group);
    }
  }
}

class _Entry {
  _Entry(this.level, this.board, this.ms);
  final int level;
  final VerifiedPuzzle board;
  final int ms;
}

List<int> _components(Puzzle p) {
  final n = p.size;
  final walls = p.walls.toList();
  final parent = List<int>.generate(walls.length, (i) => i);
  int find(int i) => parent[i] == i ? i : parent[i] = find(parent[i]);
  final owner = <int, int>{};
  for (final (i, (a, b)) in walls.indexed) {
    final vertical = b == a + 1;
    final row = a ~/ n;
    final column = b % n;
    final ends = vertical
        ? [row * (n + 1) + column, (row + 1) * (n + 1) + column]
        : [(b ~/ n) * (n + 1) + a % n, (b ~/ n) * (n + 1) + a % n + 1];
    for (final v in ends) {
      final other = owner[v];
      if (other == null) {
        owner[v] = i;
      } else {
        parent[find(i)] = find(other);
      }
    }
  }
  final sizes = <int, int>{};
  for (var i = 0; i < walls.length; i++) {
    sizes.update(find(i), (v) => v + 1, ifAbsent: () => 1);
  }
  return sizes.values.toList()..sort();
}

String _pct(num part, num whole) =>
    whole == 0 ? '-' : '${(100 * part / whole).round()}%';

String _mean(Iterable<num> values) => values.isEmpty
    ? '-'
    : (values.fold<double>(0, (a, b) => a + b) / values.length).toStringAsFixed(
        1,
      );

void _summarise(String label, List<_Entry> group) {
  if (group.isEmpty) return;
  var unique = 0;
  var guessFree = 0;
  final tiers = <int, int>{};
  final difficulty = <double>[];
  final expected = <double>[];
  final multipliers = <double>[];
  final forced = <double>[];
  final traps = <int>[];
  final depth = <int>[];
  final clues = <int>[];
  final wallEdges = <int>[];
  final components = <int>[];
  final biggest = <int>[];
  final times = <int>[];
  final nodes = <int>[];
  var withWalls = 0;
  var longBarrier = 0;
  var redundantBoards = 0;
  var wallBoardsChecked = 0;
  final sizes = <int, int>{};
  final shapes = <String>{};
  final fingerprints = <String, int>{};
  var duplicates = 0;
  var near = 0;
  final recent = <Puzzle>[];
  final mechanics = <String, int>{};
  for (final e in group) {
    final p = e.board.puzzle;
    sizes.update(p.size, (v) => v + 1, ifAbsent: () => 1);
    final proof = solve(p, budget: 600000);
    nodes.add(proof.nodes);
    final isUnique = proof.unique;
    if (isUnique) unique++;
    final result = deduce(p);
    if (result.solved) {
      if (isUnique) guessFree++;
    }
    tiers.update(
      result.solved ? result.hardestTier : 0,
      (v) => v + 1,
      ifAbsent: () => 1,
    );
    difficulty.add(logicDifficulty(result));
    if (isUnique) {
      final walk = analyzeWalk(p, e.board.solution);
      forced.add(walk.forcedMoveRatio);
      traps.add(walk.trapCount);
      depth.add(walk.trapDepth);
      final ms = expectedSolveMs(p, result, walk);
      expected.add(ms / 1000);
      multipliers.add((((ms / 16000) * 4).round() / 4).clamp(1.0, 4.0));
    }
    clues.add(p.checkpoints.length);
    wallEdges.add(p.walls.length);
    times.add(e.ms);
    final parts = _components(p);
    components.add(parts.length);
    if (parts.isNotEmpty) {
      withWalls++;
      biggest.add(parts.last);
      if (parts.last >= 5) longBarrier++;
      // A formation is redundant when the board stays unique and logic-solvable
      // without it.
      var redundant = false;
      wallBoardsChecked++;
      if (isUnique && result.solved) {
        final walls = p.walls.toList();
        final n = p.size;
        // Group edges by component again to remove one whole formation.
        final groups = _groupEdges(walls, n);
        for (final formation in groups) {
          final without = Puzzle(
            n,
            p.checkpoints,
            walls: [
              for (final w in walls)
                if (!formation.contains(w)) w,
            ],
            iceTiles: p.iceTiles,
            gate: p.gate,
            portal: p.portal,
          );
          final again = deduce(without);
          if (again.solved &&
              again.hardestTier <= result.hardestTier &&
              logicDifficulty(again) < logicDifficulty(result) + 1 &&
              solve(without, budget: 600000).unique) {
            redundant = true;
          }
        }
      }
      if (redundant) redundantBoards++;
    }
    final flags =
        '${p.walls.isNotEmpty ? 'w' : ''}${p.iceTiles.isNotEmpty ? 'i' : ''}'
        '${p.gate != null ? 'g' : ''}${p.portal != null ? 'p' : ''}';
    mechanics.update(
      flags.isEmpty ? 'plain' : flags,
      (v) => v + 1,
      ifAbsent: () => 1,
    );
    shapes.add('${p.size}/$flags/${parts.length}/${p.checkpoints.length ~/ 3}');
    final key = canonicalBoard(p);
    if (fingerprints.containsKey(key)) duplicates++;
    fingerprints[key] = e.level;
    if (p.size >= 5 && recent.any((o) => boardSimilarity(p, o) >= 0.92)) near++;
    recent.add(p);
    if (recent.length > 8) recent.removeAt(0);
  }
  times.sort();
  final n = group.length;
  stdout
    ..writeln('--- $label: $n boards')
    ..writeln(
      'sizes ${(sizes.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}:${e.value}').join(' ')}',
    )
    ..writeln('mechanics $mechanics')
    ..writeln(
      'unique under current rules ${_pct(unique, n)}   logic-solvable (no guessing) ${_pct(guessFree, n)}',
    )
    ..writeln('hardest tier needed $tiers   (0 = logic cannot finish)')
    ..writeln(
      'logic difficulty mean ${_mean(difficulty)}  p90 ${(difficulty.toList()..sort())[(n * 0.9).floor().clamp(0, n - 1)].toStringAsFixed(1)}',
    )
    ..writeln(
      'forced-move share mean ${_mean(forced.map((v) => v * 100))}%   wrong options per board ${_mean(traps)}  deepest ${_mean(depth)}',
    )
    ..writeln(
      'model solve time mean ${_mean(expected)} s, star multiplier mean ${_mean(multipliers)}',
    )
    ..writeln(
      'checkpoints mean ${_mean(clues)}   wall edges mean ${_mean(wallEdges)}',
    )
    ..writeln(
      'boards with walls ${_pct(withWalls, n)}; of those: formations per board ${_mean(components.where((c) => c > 0))}, largest formation ${_mean(biggest)} edges, boards with a barrier of 5+ edges ${_pct(longBarrier, withWalls)}, boards with a formation that changes nothing ${_pct(redundantBoards, wallBoardsChecked)}',
    )
    ..writeln(
      'distinct (size, mechanics, formations, clue band) shapes: ${shapes.length}',
    )
    ..writeln(
      'exact/symmetric duplicates $duplicates; near-duplicates of the previous 8 boards ${_pct(near, n)}',
    )
    ..writeln(
      'generation ms median ${times[n ~/ 2]} p95 ${times[(n * 0.95).floor().clamp(0, n - 1)]} max ${times.last}   solver nodes mean ${_mean(nodes)}',
    );
  stdout.writeln(
    'size-only check: correlation of difficulty with size ${_correlation(group.map((e) => e.board.puzzle.size.toDouble()).toList(), difficulty).toStringAsFixed(2)}',
  );
}

List<Set<(int, int)>> _groupEdges(List<(int, int)> walls, int n) {
  final parent = List<int>.generate(walls.length, (i) => i);
  int find(int i) => parent[i] == i ? i : parent[i] = find(parent[i]);
  final owner = <int, int>{};
  for (final (i, (a, b)) in walls.indexed) {
    final vertical = b == a + 1;
    final row = a ~/ n;
    final column = b % n;
    final ends = vertical
        ? [row * (n + 1) + column, (row + 1) * (n + 1) + column]
        : [(b ~/ n) * (n + 1) + a % n, (b ~/ n) * (n + 1) + a % n + 1];
    for (final v in ends) {
      final other = owner[v];
      if (other == null) {
        owner[v] = i;
      } else {
        parent[find(i)] = find(other);
      }
    }
  }
  final groups = <int, Set<(int, int)>>{};
  for (var i = 0; i < walls.length; i++) {
    groups.putIfAbsent(find(i), () => {}).add(walls[i]);
  }
  return groups.values.toList();
}

double _correlation(List<double> x, List<double> y) {
  final n = x.length;
  if (n < 3) return 0;
  final mx = x.reduce((a, b) => a + b) / n;
  final my = y.reduce((a, b) => a + b) / n;
  var sxy = 0.0, sxx = 0.0, syy = 0.0;
  for (var i = 0; i < n; i++) {
    sxy += (x[i] - mx) * (y[i] - my);
    sxx += (x[i] - mx) * (x[i] - mx);
    syy += (y[i] - my) * (y[i] - my);
  }
  return sxx == 0 || syy == 0 ? 0 : sxy / math.sqrt(sxx * syy);
}
