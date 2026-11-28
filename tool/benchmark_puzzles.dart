import 'dart:io';

import '../lib/logic/engine/schedule.dart';
import '../lib/logic/puzzle_generator.dart';
import '../lib/logic/puzzle_profile.dart';

/// Measures generation latency by band and board size on this machine.
///
///     dart run tool/benchmark_puzzles.dart [boards-per-group]
///
/// Reports cold (first board of a group) and warm medians, the 95th and 99th
/// percentile, the worst board, solver nodes and the share of boards that
/// needed a relaxed spec. Timings depend on the host; counts do not.
void main(List<String> args) {
  final perGroup = args.isEmpty ? 12 : int.parse(args[0]);
  stdout.writeln(
    'group                 n  cold  p50   p95   p99   max   nodes  attempts  fallback',
  );
  final all = <int>[];
  for (final band in DifficultyBand.values) {
    for (final size in const [4, 5, 6, 7]) {
      final times = <int>[];
      var nodes = 0;
      var attempts = 0;
      var fallbacks = 0;
      var count = 0;
      for (var i = 0; i < perGroup; i++) {
        final spec = PuzzleSpec(
          id: 'bench/${band.name}/$size/$i',
          kind: GenerationKind.campaign,
          size: size,
          band: band,
          archetype: i.isEven ? Archetype.openOrder : Archetype.corridors,
          walls: !i.isEven,
        );
        final stats = GenerationStats();
        final watch = Stopwatch()..start();
        try {
          generatePuzzle(spec, stats: stats);
        } catch (_) {
          continue;
        }
        watch.stop();
        times.add(watch.elapsedMilliseconds);
        nodes += stats.solverNodes;
        attempts += stats.attempts;
        if (stats.fallback > 0) fallbacks++;
        count++;
      }
      if (count == 0) continue;
      all.addAll(times);
      final cold = times.first;
      final sorted = [...times]..sort();
      int pct(double p) =>
          sorted[(sorted.length * p).floor().clamp(0, sorted.length - 1)];
      stdout.writeln(
        '${'${band.name} ${size}x$size'.padRight(20)} ${count.toString().padLeft(2)} '
        '${cold.toString().padLeft(5)} ${pct(0.5).toString().padLeft(4)} '
        '${pct(0.95).toString().padLeft(5)} ${pct(0.99).toString().padLeft(5)} '
        '${sorted.last.toString().padLeft(5)} '
        '${(nodes ~/ count).toString().padLeft(7)} '
        '${(attempts / count).toStringAsFixed(1).padLeft(8)} '
        '${(100 * fallbacks / count).round().toString().padLeft(7)}%',
      );
    }
  }
  all.sort();
  stdout.writeln(
    'all boards: ${all.length}, median ${all[all.length ~/ 2]} ms, '
    'p95 ${all[(all.length * 0.95).floor()]} ms, worst ${all.last} ms',
  );
}
