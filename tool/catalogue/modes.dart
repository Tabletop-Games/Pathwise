import 'package:pathwise/logic/engine/schedule.dart';

import 'check.dart';

/// Checks Daily Challenge and Time Attack boards in this process. Returns the
/// lines describing every failure and every repeat inside one day or run.
List<String> validateModes({required int days, required int runs}) {
  final problems = <String>[];
  var index = 0;
  final seen = <int, String>{};
  void check(String id, String group, LevelResult result) {
    if (!result.passed) problems.add('$id: ${result.failures.join(', ')}');
    final earlier = seen[result.canonical];
    if (earlier != null && earlier.split('|').first == group) {
      problems.add('$id repeats ${earlier.split('|').last} in the same $group');
    }
    seen[result.canonical] = '$group|$id';
  }

  for (var day = 0; day < days; day++) {
    final date = DateTime.utc(2026, 1, 1).add(Duration(days: day * 3));
    final key =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    for (final checkpoint in [1, 2, null]) {
      final spec = dailySpec(key, checkpoint);
      check(spec.id, key, checkSpec(spec, index++, worker: 0));
    }
  }
  for (var run = 0; run < runs; run++) {
    for (var board = 0; board < 12; board++) {
      final spec = attackSpec('run$run/$board', board);
      check(spec.id, 'run$run', checkSpec(spec, index++, worker: 0));
    }
  }
  return problems;
}
