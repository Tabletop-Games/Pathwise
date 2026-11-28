import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle.dart';

import 'candidate.dart';
import 'ledger.dart';
import 'pool.dart';
import 'workspace.dart';

/// How alike two nearby boards may be before the later one is rejected.
const defaultSimilarity = 0.92;

/// How many levels back a board is compared with for near duplicates.
const defaultSimilarityWindow = 8;

/// A snapshot of a run, for the progress line and `status.json`.
final class Progress {
  const Progress({
    required this.done,
    required this.total,
    required this.accepted,
    required this.unresolved,
    required this.candidates,
    required this.seconds,
    required this.rejections,
    required this.head,
  });

  /// Levels settled this run, accepted or unresolved, out of [total].
  final int done;
  final int total;
  final int accepted;
  final int unresolved;
  final int candidates;
  final double seconds;
  final Map<String, int> rejections;

  /// The lowest level not yet settled, or 0 when all are.
  final int head;

  double get levelsPerSecond => seconds > 0 ? done / seconds : 0;
  double get candidatesPerSecond => seconds > 0 ? candidates / seconds : 0;
  double get etaSeconds =>
      done > 0 ? (total - done) / (done / seconds) : double.nan;

  Map<String, Object?> toJson() => {
    'updated': DateTime.now().toUtc().toIso8601String(),
    'done': done,
    'total': total,
    'accepted': accepted,
    'unresolved': unresolved,
    'candidates': candidates,
    'seconds': seconds.round(),
    'levelsPerSecond': double.parse(levelsPerSecond.toStringAsFixed(3)),
    'head': head,
    'rejections': rejections,
  };
}

/// What a run did.
final class ProductionSummary {
  const ProductionSummary({
    required this.stopped,
    required this.progress,
    required this.unresolvedLevels,
  });

  final bool stopped;
  final Progress progress;
  final List<int> unresolvedLevels;
}

/// Counts that survive restarts, in `stats.json`.
final class ProductionStats {
  ProductionStats();

  int accepted = 0;
  int unresolved = 0;
  int candidates = 0;
  int candidateMilliseconds = 0;
  final Map<String, int> rejections = {};
  final Map<String, int> acceptedByBand = {};
  final Map<String, int> candidatesByBand = {};

  /// Candidates needed for each accepted level: `1`, `2`, ... and `10+`.
  final Map<String, int> needed = {};

  void bump(Map<String, int> map, String key, [int by = 1]) =>
      map.update(key, (n) => n + by, ifAbsent: () => by);

  Map<String, Object?> toJson() => {
    'accepted': accepted,
    'unresolved': unresolved,
    'candidates': candidates,
    'candidateMilliseconds': candidateMilliseconds,
    'rejections': rejections,
    'acceptedByBand': acceptedByBand,
    'candidatesByBand': candidatesByBand,
    'needed': needed,
  };

  static ProductionStats read(File file) {
    final stats = ProductionStats();
    if (!file.existsSync()) return stats;
    try {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      stats
        ..accepted = json['accepted']! as int
        ..unresolved = json['unresolved']! as int
        ..candidates = json['candidates']! as int
        ..candidateMilliseconds = json['candidateMilliseconds']! as int;
      void load(String key, Map<String, int> into) =>
          into.addAll(Map<String, int>.from(json[key]! as Map));
      load('rejections', stats.rejections);
      load('acceptedByBand', stats.acceptedByBand);
      load('candidatesByBand', stats.candidatesByBand);
      load('needed', stats.needed);
    } on Object {
      // Statistics are informational. A damaged file starts again.
    }
    return stats;
  }

  void write(File file) {
    final staging = File('${file.path}.tmp')
      ..writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(toJson())}\n',
      );
    staging.renameSync(file.path);
  }
}

final class _Held {
  _Held(this.outcome, this.puzzle);
  final CandidateOutcome outcome;
  final Puzzle puzzle;
}

final class _Level {
  _Level(this.level, this.next, this.end, this.budget, this.reasons);

  final int level;
  int next;

  /// The highest candidate number that may be tried, exclusive.
  final int end;

  /// How many candidates that did real work may be spent.
  final int budget;
  int spent = 0;
  final Map<String, int> reasons;
  int outstanding = 0;
  _Held? held;
  bool done = false;

  bool get exhausted => next >= end || spent >= budget;
}

/// Produces the certified catalogue levels in [levels].
///
/// Workers generate candidates speculatively, but the coordinator settles
/// levels strictly in ascending order. For each level it takes the first
/// candidate, in candidate order, that passes the intrinsic checks and is not
/// a duplicate of an earlier accepted board or too like one of the previous
/// [similarityWindow] levels. The result therefore depends on the engine, the
/// level list and the budget, never on the number of workers or on timing.
///
/// A rejected candidate is never a fallback: the next candidate is tried. A
/// level that uses up its budget is recorded as unresolved and nothing is
/// accepted for it.
Future<ProductionSummary> produce({
  required ProductionDir dir,
  required ProductionState state,
  required int engineSlot,
  required CandidateRunner runner,
  required List<int> levels,
  required int budget,
  Map<int, UnresolvedLevel> previous = const {},
  double similarity = defaultSimilarity,
  int similarityWindow = defaultSimilarityWindow,
  bool Function()? shouldStop,
  void Function(Progress progress)? onProgress,
  Duration progressEvery = const Duration(seconds: 1),
}) {
  final producer = _Producer(
    dir: dir,
    state: state,
    engineSlot: engineSlot,
    runner: runner,
    levels: levels,
    budget: budget,
    previous: previous,
    similarity: similarity,
    similarityWindow: similarityWindow,
    shouldStop: shouldStop,
    onProgress: onProgress,
    progressEvery: progressEvery,
  );
  return producer.run();
}

final class _Producer {
  _Producer({
    required this.dir,
    required this.state,
    required this.engineSlot,
    required this.runner,
    required List<int> levels,
    required this.budget,
    required this.previous,
    required this.similarity,
    required this.similarityWindow,
    required this.shouldStop,
    required this.onProgress,
    required this.progressEvery,
  }) : _todo = levels,
       _window = (runner.capacity * 6).clamp(24, 4096),
       _stats = ProductionStats.read(dir.stats);

  final ProductionDir dir;
  final ProductionState state;
  final int engineSlot;
  final CandidateRunner runner;
  final int budget;
  final Map<int, UnresolvedLevel> previous;
  final double similarity;
  final int similarityWindow;
  final bool Function()? shouldStop;
  final void Function(Progress progress)? onProgress;
  final Duration progressEvery;

  final List<int> _todo;
  final int _window;
  final ProductionStats _stats;
  late final UnresolvedLog _log = UnresolvedLog(dir.unresolved);
  final Map<int, _Level> _levels = {};
  final Completer<ProductionSummary> _finished = Completer();
  final Stopwatch _clock = Stopwatch()..start();
  final Map<String, int> _runRejections = {};
  final List<int> _unresolved = [];
  int _head = 0;
  int _inFlight = 0;
  int _candidates = 0;
  int _accepted = 0;
  bool _stopping = false;

  Future<ProductionSummary> run() {
    final ticker = Timer.periodic(progressEvery, (_) => _tick());
    _finished.future.whenComplete(ticker.cancel);
    _pump();
    return _finished.future;
  }

  int _lastSave = 0;

  Progress _progress() => Progress(
    done: _head,
    total: _todo.length,
    accepted: _accepted,
    unresolved: _unresolved.length,
    candidates: _candidates,
    seconds: _clock.elapsedMilliseconds / 1000,
    rejections: Map.of(_runRejections),
    head: _head < _todo.length ? _todo[_head] : 0,
  );

  void _tick() {
    final progress = _progress();
    onProgress?.call(progress);
    state.log.flush();
    final now = _clock.elapsedMilliseconds;
    if (now - _lastSave > 20000) {
      _lastSave = now;
      _stats.write(dir.stats);
    }
    dir.status.writeAsStringSync('${jsonEncode(progress.toJson())}\n');
    _pump();
  }

  _Level _at(int index) => _levels.putIfAbsent(index, () {
    final level = _todo[index];
    final prior = previous[level];
    final start = prior?.candidates ?? 0;
    // Candidates that fail before the solver runs cost almost nothing and do
    // not use the budget; the total is still bounded.
    return _Level(
      level,
      start,
      (start + budget * 8).clamp(0, maxCandidate + 1),
      budget,
      Map.of(prior?.reasons ?? const {}),
    );
  });

  void _pump() {
    if (_finished.isCompleted) return;
    if (!_stopping && (shouldStop?.call() ?? false)) _stopping = true;
    _commit();
    if (!_stopping) {
      final last = (_head + _window).clamp(0, _todo.length);
      for (var i = _head; i < last && _inFlight < runner.capacity * 2; i++) {
        final s = _at(i);
        if (s.done || s.outstanding > 0 || s.held != null || s.exhausted) {
          continue;
        }
        s.outstanding = 1;
        _inFlight++;
        runner.run(s.level, s.next).then((outcome) => _onResult(s, outcome));
      }
    }
    if (_inFlight == 0 && (_head >= _todo.length || _stopping)) {
      _complete(stopped: _head < _todo.length);
    }
  }

  void _onResult(_Level s, CandidateOutcome outcome) {
    _inFlight--;
    s.outstanding = 0;
    _candidates++;
    _stats
      ..candidates += 1
      ..candidateMilliseconds += outcome.milliseconds;
    _stats.bump(_stats.candidatesByBand, campaignSpec(s.level).band.name);
    if (!outcome.cheap) s.spent++;
    if (outcome.valid) {
      try {
        final puzzle = decodeLevel(outcome.record!).board.puzzle;
        final why = state.duplicateOf(outcome.canonical, puzzle, s.level);
        if (why == null) {
          s.held = _Held(outcome, puzzle);
        } else {
          _reject(s, why);
        }
      } on Object {
        _reject(s, 'codec_mismatch');
      }
    } else {
      _reject(s, outcome.primary);
    }
    _pump();
  }

  void _reject(_Level s, String reason) {
    _stats.bump(_stats.rejections, reason);
    _runRejections.update(reason, (n) => n + 1, ifAbsent: () => 1);
    s.reasons.update(reason, (n) => n + 1, ifAbsent: () => 1);
    s.next++;
  }

  String? _tooSimilar(int level, Puzzle puzzle) {
    if (puzzle.size < 5) return null;
    for (var other = level - similarityWindow; other < level; other++) {
      if (other < 1 || !state.has(other)) continue;
      final earlier = state.boardOf(other);
      if (earlier.size == puzzle.size &&
          boardSimilarity(puzzle, earlier) >= similarity) {
        return 'near_duplicate';
      }
    }
    return null;
  }

  void _commit() {
    while (_head < _todo.length) {
      final s = _at(_head);
      final held = s.held;
      if (held != null) {
        final why =
            state.duplicateOf(held.outcome.canonical, held.puzzle, s.level) ??
            _tooSimilar(s.level, held.puzzle);
        if (why != null) {
          s.held = null;
          _reject(s, why);
          continue;
        }
        final outcome = held.outcome;
        state.add(
          AcceptedEntry(
            level: s.level,
            candidate: outcome.candidate,
            engine: engineSlot,
            milliseconds: outcome.milliseconds,
            canonical: outcome.canonical,
            record: outcome.record!,
          ),
          board: held.puzzle,
        );
        _accepted++;
        _stats
          ..accepted += 1
          ..bump(_stats.acceptedByBand, campaignSpec(s.level).band.name)
          ..bump(_stats.needed, _needed(outcome.candidate - _startOf(s.level)));
        s.done = true;
        s.held = null;
        _levels.remove(_head);
        _head++;
        continue;
      }
      if (s.exhausted) {
        final entry = UnresolvedLevel(
          level: s.level,
          candidates: s.next,
          reasons: s.reasons,
        );
        _log.append(entry);
        _unresolved.add(s.level);
        _stats.unresolved += 1;
        s.done = true;
        _levels.remove(_head);
        _head++;
        continue;
      }
      break;
    }
  }

  int _startOf(int level) => previous[level]?.candidates ?? 0;

  String _needed(int zeroBased) =>
      zeroBased + 1 >= 10 ? '10+' : '${zeroBased + 1}';

  void _complete({required bool stopped}) {
    state.log.flush();
    _stats.write(dir.stats);
    final progress = _progress();
    onProgress?.call(progress);
    dir.status.writeAsStringSync('${jsonEncode(progress.toJson())}\n');
    _finished.complete(
      ProductionSummary(
        stopped: stopped,
        progress: progress,
        unresolvedLevels: List.of(_unresolved),
      ),
    );
  }
}
