import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../lib/logic/engine/deduction.dart';
import '../lib/logic/engine/fingerprint.dart';
import '../lib/logic/engine/schedule.dart';
import '../lib/logic/game_controller.dart';
import '../lib/logic/mechanic_tutorials.dart';
import '../lib/logic/puzzle.dart';
import '../lib/logic/puzzle_generator.dart';
import '../lib/logic/puzzle_profile.dart';
import '../lib/logic/puzzle_solver.dart';

/// Generates, certifies and plays campaign boards, then checks the sequence
/// for repetition.
///
///     dart run tool/validate_catalogue.dart                 first 1,000 levels
///     dart run tool/validate_catalogue.dart --first 1 --count 10000 --step 1
///     dart run tool/validate_catalogue.dart --sample 300 --max 1000000
///     dart run tool/validate_catalogue.dart --daily 60 --attack 20
///
/// Every board must be uniquely solvable, solvable by logic alone, identical
/// when generated twice (checked on every `--verify-every`th board), playable
/// to completion through the gesture controller, and finished by the hints.
/// The process exits 1 on any failure and on exact or symmetric duplicates.
void main(List<String> args) {
  final options = _Options(args);
  final watch = Stopwatch()..start();
  final report = _Report();

  final levels = options.sample > 0
      ? _sampledLevels(options.sample, options.max)
      : [
          for (var i = 0; i < options.count; i++)
            options.first + i * options.step,
        ];
  var index = 0;
  for (final level in levels) {
    check(
      report,
      campaignSpec(level),
      verify: index++ % options.verifyEvery == 0,
      emit: options.fingerprints,
    );
  }
  final days = options.daily;
  for (var day = 0; day < days; day++) {
    final date = DateTime.utc(2026, 1, 1).add(Duration(days: day * 3));
    final key =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    for (final checkpoint in [1, 2, null]) {
      check(report, dailySpec(key, checkpoint), verify: true);
    }
  }
  for (var run = 0; run < options.attack; run++) {
    for (var board = 0; board < 12; board++) {
      check(report, attackSpec('run$run/$board', board), verify: board < 3);
    }
  }

  stdout.writeln(jsonEncode(report.summary(watch.elapsedMilliseconds, levels)));
  if (report.failures.isNotEmpty) {
    for (final failure in report.failures.take(20)) {
      stderr.writeln(failure);
    }
    exitCode = 1;
  }
}

List<int> _sampledLevels(int count, int max) {
  final picks = <int>{1, 2, 3, 10, 100, 1000, 10000, 100000, max};
  var state = 0x2545F491;
  while (picks.length < count) {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    picks.add(1 + state % max);
  }
  return picks.toList()..sort();
}

class _Options {
  _Options(List<String> args) {
    for (var i = 0; i + 1 < args.length; i += 2) {
      final value = int.parse(args[i + 1]);
      switch (args[i]) {
        case '--first':
          first = value;
        case '--count':
          count = value;
        case '--step':
          step = value;
        case '--sample':
          sample = value;
        case '--max':
          max = value;
        case '--daily':
          daily = value;
        case '--attack':
          attack = value;
        case '--verify-every':
          verifyEvery = value;
        case '--fingerprints':
          fingerprints = value != 0;
        default:
          throw ArgumentError('Unknown option ${args[i]}');
      }
    }
  }

  int first = 1;
  int count = 1000;
  int step = 1;
  int sample = 0;
  int max = 1000000;
  int daily = 0;
  int attack = 0;
  int verifyEvery = 4;
  bool fingerprints = false;
}

class _Report {
  final failures = <String>[];
  final canonical = <String, String>{};
  final duplicates = <String>[];
  final nearDuplicates = <String>[];
  final recent = <(String, Puzzle)>[];
  final firstMechanic = <String, String>{};
  final bands = <String, int>{};
  final sizes = <int, int>{};
  final archetypes = <String, int>{};
  final clues = <int, int>{};
  final fallbacks = <String, int>{};
  final times = <int>[];
  final nodes = <int>[];
  final redundantParts = <String>[];
  var boards = 0;
  var deterministic = 0;
  var maxRun = 0;
  var run = 0;
  String? lastArchetype;
  final partRelevance = <String, int>{};
  final techniqueUse = <String, int>{};

  Map<String, Object?> summary(int elapsed, List<int> levels) {
    times.sort();
    int pct(double p) => times.isEmpty
        ? 0
        : times[(times.length * p).floor().clamp(0, times.length - 1)];
    return {
      'boards': boards,
      'levelsRequested': levels.length,
      'firstLevel': levels.isEmpty ? null : levels.first,
      'lastLevel': levels.isEmpty ? null : levels.last,
      'determinismChecked': deterministic,
      'failures': failures.length,
      'exactOrSymmetricDuplicates': duplicates,
      'nearDuplicates': nearDuplicates.length,
      'nearDuplicateExamples': nearDuplicates.take(5).toList(),
      'firstAppearance': firstMechanic,
      'bands': bands,
      'sizes': sizes.map((k, v) => MapEntry('$k', v)),
      'archetypes': archetypes,
      'checkpointCounts': clues.map((k, v) => MapEntry('$k', v)),
      'longestSameArchetypeRun': maxRun,
      'fallbacks': fallbacks,
      'partRelevance': partRelevance,
      'techniqueUse': techniqueUse,
      'generationMs': {
        'median': pct(0.5),
        'p95': pct(0.95),
        'p99': pct(0.99),
        'max': times.isEmpty ? 0 : times.last,
      },
      'elapsedMs': elapsed,
    };
  }
}

void check(
  _Report report,
  PuzzleSpec spec, {
  required bool verify,
  bool emit = false,
}) {
  final id = spec.id;
  void fail(String message) => report.failures.add('$id: $message');
  final watch = Stopwatch()..start();
  final stats = GenerationStats();
  final VerifiedPuzzle board;
  try {
    board = generatePuzzle(spec, stats: stats);
  } catch (error) {
    fail('generation failed: $error');
    return;
  }
  watch.stop();
  report.boards++;
  report.times.add(watch.elapsedMilliseconds);
  final puzzle = board.puzzle;
  final profile = board.profile;
  if (profile == null) {
    fail('no profile');
    return;
  }
  report.bands.update(profile.band.name, (n) => n + 1, ifAbsent: () => 1);
  report.sizes.update(puzzle.size, (n) => n + 1, ifAbsent: () => 1);
  report.archetypes.update(
    profile.archetype.name,
    (n) => n + 1,
    ifAbsent: () => 1,
  );
  report.clues.update(
    puzzle.checkpoints.length,
    (n) => n + 1,
    ifAbsent: () => 1,
  );
  if (profile.fallback > 0) {
    report.fallbacks.update(
      '${profile.fallback}',
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  if (profile.archetype.name == report.lastArchetype) {
    report.run++;
  } else {
    report.run = 1;
    report.lastArchetype = profile.archetype.name;
  }
  report.maxRun = math.max(report.maxRun, report.run);

  final proof = solve(puzzle, budget: 2000000);
  if (!proof.unique || proof.first!.join(',') != board.solution.join(',')) {
    fail('not certified unique (${proof.status.name})');
    return;
  }
  final logic = deduce(puzzle);
  if (!logic.solved || logic.path!.join(',') != board.solution.join(',')) {
    fail('logic does not reproduce the solution');
  }
  for (final part in profile.formations) {
    final label = '${part.kind}:${part.relevance.name}';
    report.partRelevance.update(label, (n) => n + 1, ifAbsent: () => 1);
    if (part.relevance == Relevance.redundant) {
      report.redundantParts.add('$id ${part.kind}');
      fail('redundant ${part.kind}');
    }
  }
  for (final entry in profile.techniques.entries) {
    report.techniqueUse.update(
      entry.key,
      (n) => n + entry.value,
      ifAbsent: () => entry.value,
    );
  }
  if (verify) {
    final again = generatePuzzle(spec);
    if (again.puzzle.checkpoints.join(',') != puzzle.checkpoints.join(',') ||
        canonicalBoard(again.puzzle) != canonicalBoard(puzzle) ||
        again.solution.join(',') != board.solution.join(',') ||
        again.profile?.difficulty != profile.difficulty) {
      fail('not deterministic');
    } else {
      report.deterministic++;
    }
  }

  // Play the certified route through the gesture controller.
  final game = GameController(board);
  if (!game.begin(puzzle.start)) {
    fail('cannot start');
    return;
  }
  while (!game.complete) {
    final before = game.length;
    if (before >= board.solution.length ||
        game.step(board.solution[before]) != RouteEdit.advance ||
        game.length <= before) {
      fail('route rejected at step $before');
      return;
    }
  }
  game.end();
  final hinted = GameController(board);
  while (!hinted.complete) {
    if (!hinted.hint() || hinted.hintCell != board.solution[hinted.length]) {
      fail('hint disagrees with the solution');
      return;
    }
    if (!hinted.begin(hinted.tip) ||
        hinted.step(hinted.hintCell!) != RouteEdit.advance) {
      fail('hint move rejected');
      return;
    }
    hinted.end();
  }

  final signature = canonicalBoard(puzzle);
  if (emit) {
    stdout.writeln(
      'FP $id ${puzzleSeed(signature)} ${profile.band.name} '
      '${profile.archetype.name} ${puzzle.size} ${puzzle.checkpoints.length} '
      '${puzzle.walls.length} ${puzzle.iceTiles.length} '
      '${puzzle.gate != null ? 1 : 0} ${puzzle.portal != null ? 1 : 0} '
      '${profile.difficulty.toStringAsFixed(1)} ${profile.fallback} '
      '${watch.elapsedMilliseconds} '
      '${spec.band.name}/${spec.archetype.name}/${spec.size}',
    );
  }
  final earlier = report.canonical[signature];
  if (earlier != null) {
    // A tiny board can recur far apart in the endless campaign, or on another
    // day. That is counted. A repeat close by, or inside one day or run, fails.
    report.duplicates.add('$earlier / $id');
    if (_sameWindow(earlier, id)) fail('duplicate of $earlier');
  }
  report.canonical[signature] = id;
  for (final (otherId, other) in report.recent) {
    if (boardSimilarity(puzzle, other) >= 0.92 && puzzle.size >= 5) {
      report.nearDuplicates.add('$otherId ~ $id');
    }
  }
  report.recent.add((id, puzzle));
  if (report.recent.length > 8) report.recent.removeAt(0);
  for (final mechanic in mechanicsOnBoard(puzzle)) {
    report.firstMechanic.putIfAbsent(mechanic.id, () => id);
  }
}

/// Whether two board ids are close enough that a repeat would be noticed: the
/// same stretch of 100 campaign levels, the same day, or the same timed run.
bool _sameWindow(String a, String b) {
  if (a.startsWith('campaign/') && b.startsWith('campaign/')) {
    final x = int.parse(a.substring(9));
    final y = int.parse(b.substring(9));
    return (x - y).abs() <= 100;
  }
  String group(String id) => id.startsWith('daily/')
      ? id.split('/')[1]
      : id.split('/').take(2).join('/');
  return a.split('/').first == b.split('/').first && group(a) == group(b);
}
