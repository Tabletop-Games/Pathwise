import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'check.dart';
import 'identity.dart';
import 'store.dart';

void _worker(List<Object?> init) {
  final id = init[0]! as int;
  final toMain = init[1]! as SendPort;
  final play = init[2]! as bool;
  final inbox = ReceivePort();
  toMain.send(['ready', id, inbox.sendPort]);
  inbox.listen((message) {
    final m = message! as List;
    switch (m[0]) {
      case 'gen':
        final start = m[1]! as int;
        final levels = List<int>.from(m[2]! as List);
        final results = [
          for (final level in levels)
            checkLevel(level, worker: id, play: play).toMessage(),
        ];
        toMain.send(['gen', id, start, results]);
      case 'verify':
        final level = m[1]! as int;
        toMain.send(['verify', id, level, regenerationDigest(level), m[2]]);
      case 'bench':
        final levels = List<int>.from(m[1]! as List);
        final watch = Stopwatch()..start();
        for (final level in levels) {
          checkLevel(level, worker: id, play: false);
        }
        toMain.send(['bench', id, levels.length, watch.elapsedMilliseconds]);
      case 'stop':
        inbox.close();
    }
  });
}

/// What a run produced.
final class RunSummary {
  RunSummary({
    required this.interrupted,
    required this.processed,
    required this.failures,
    required this.fallbacks,
    required this.duplicates,
    required this.seconds,
  });
  final bool interrupted;
  final int processed;
  final int failures;
  final int fallbacks;
  final int duplicates;
  final double seconds;
}

class _Verify {
  _Verify(this.level, this.digest, this.origin);
  final int level;
  final int digest;
  final int origin;
}

String formatDuration(double seconds) {
  if (seconds.isNaN || seconds.isInfinite || seconds < 0) return '--';
  final total = seconds.round();
  final h = total ~/ 3600;
  final m = total % 3600 ~/ 60;
  final s = total % 60;
  return h > 0
      ? '${h}h${m.toString().padLeft(2, '0')}m'
      : m > 0
      ? '${m}m${s.toString().padLeft(2, '0')}s'
      : '${s}s';
}

/// Runs the levels of [levels] that [store] has not finished, on [workers]
/// isolates, writing results as chunks complete.
///
/// Stops cleanly after the chunks in flight when Ctrl-C arrives or a `STOP`
/// file appears in the run directory. Nothing is lost: the next run carries on
/// from the last closed chunk.
Future<RunSummary> runValidation({
  required RunStore store,
  required LevelSet levels,
  required int workers,
  required int chunk,
  required int verifyEvery,
  required bool play,
  bool printFingerprints = false,
}) async {
  final loaded = store.load();
  final records = [...loaded.records];
  final fingerprints = store.loadFingerprints({
    for (final record in records) record.level,
  });
  final byHash = <int, int>{};
  final rawByLevel = <int, int>{};
  var duplicates = 0;
  for (final entry in fingerprints.entries) {
    if (byHash.containsKey(entry.value.canonical)) duplicates++;
    byHash.putIfAbsent(entry.value.canonical, () => entry.key);
    rawByLevel[entry.key] = entry.value.raw;
  }
  var failures = records.where((r) => !r.passed).length;
  var fallbacks = records.where((r) => r.fallback > 0).length;
  var determinismChecked = 0;
  var determinismFailed = 0;

  final chunks = <int, List<int>>{};
  for (var i = 0; i < levels.length; i += chunk) {
    final group = levels.levels.sublist(i, (i + chunk).clamp(0, levels.length));
    chunks[group.first] = group;
  }
  final queue = Queue<int>.of([
    for (final start in chunks.keys)
      if (!loaded.done.contains(start)) start,
  ]);
  final total = levels.length;
  var finished = records.length;
  final startedWith = finished;
  final verifyQueue = Queue<_Verify>();
  var verifyDue = 0;
  var inFlight = 0;
  var stopping = false;
  var interrupted = false;

  store.open();
  final inbox = ReceivePort();
  final ports = <int, SendPort>{};
  final isolates = <Isolate>[];
  final watch = Stopwatch()..start();
  final done = Completer<void>();
  final workerCount = workers.clamp(1, 64);

  final idle = <int>{};

  void maybeFinish() {
    if (inFlight == 0 &&
        verifyQueue.isEmpty &&
        (queue.isEmpty || stopping) &&
        !done.isCompleted) {
      done.complete();
    }
  }

  void assign(int worker) {
    final port = ports[worker]!;
    // A second, independent worker regenerates every board chosen for
    // verification, so a result that depends on worker state shows up.
    if (verifyQueue.isNotEmpty &&
        (workerCount == 1 || verifyQueue.first.origin != worker)) {
      final task = verifyQueue.removeFirst();
      inFlight++;
      idle.remove(worker);
      port.send(['verify', task.level, task.digest]);
      return;
    }
    if (!stopping && queue.isNotEmpty) {
      final start = queue.removeFirst();
      inFlight++;
      idle.remove(worker);
      port.send(['gen', start, chunks[start]]);
      return;
    }
    idle.add(worker);
    maybeFinish();
  }

  void kick() {
    for (final worker in idle.toList()) {
      if (idle.contains(worker)) assign(worker);
    }
  }

  inbox.listen((message) async {
    final m = message! as List;
    switch (m[0]) {
      case 'ready':
        final worker = m[1]! as int;
        ports[worker] = m[2]! as SendPort;
        assign(worker);
      case 'gen':
        final worker = m[1]! as int;
        final start = m[2]! as int;
        final results = [
          for (final raw in m[3]! as List)
            LevelResult.fromMessage(raw! as List),
        ];
        for (final result in results) {
          final earlier = byHash[result.canonical];
          if (earlier != null && earlier != result.level) {
            duplicates++;
            final exact = rawByLevel[earlier] == result.raw;
            store.appendFailure({
              'level': earlier < result.level ? result.level : earlier,
              'kind': 'duplicate',
              'duplicateOf': earlier < result.level ? earlier : result.level,
              'exact': exact,
              'canonical': hex64(result.canonical),
            });
          } else {
            byHash[result.canonical] = result.level;
          }
          rawByLevel[result.level] = result.raw;
          if (!result.passed) {
            failures++;
            store.appendFailure(failureDetail(result));
          }
          if (result.fallback > 0) fallbacks++;
          if (printFingerprints) {
            stdout.writeln(
              'FP ${result.level} ${hex64(result.canonical)} ${hex64(result.raw)}',
            );
          }
          if (verifyEvery > 0 && result.level % verifyEvery == 0) {
            verifyQueue.add(_Verify(result.level, result.digest, worker));
            verifyDue++;
          }
        }
        await store.appendChunk(start, results);
        finished += results.length;
        inFlight--;
        assign(worker);
        kick();
      case 'verify':
        final worker = m[1]! as int;
        final level = m[2]! as int;
        determinismChecked++;
        if (m[3] != m[4]) {
          determinismFailed++;
          failures++;
          store.appendFailure({
            'level': level,
            'kind': 'nondeterministic',
            'detail': 'a second worker built a different board',
          });
        }
        inFlight--;
        assign(worker);
        kick();
    }
  });

  for (var i = 0; i < workerCount; i++) {
    isolates.add(await Isolate.spawn(_worker, [i, inbox.sendPort, play]));
  }

  StreamSubscription<ProcessSignal>? signal;
  try {
    signal = ProcessSignal.sigint.watch().listen((_) {
      if (!stopping) {
        stopping = true;
        interrupted = true;
        stdout.writeln('\nStopping after the chunks in flight…');
      }
    });
  } on Exception {
    // Signals are unavailable on some platforms; the STOP file still works.
  }

  final tty = stdout.hasTerminal;
  final timer = Timer.periodic(Duration(seconds: tty ? 1 : 10), (_) {
    if (store.stopFile.existsSync() && !stopping) {
      stopping = true;
      interrupted = true;
      stdout.writeln('\nSTOP file found: stopping after the chunks in flight…');
    }
    final seconds = watch.elapsedMilliseconds / 1000;
    final rate = seconds > 0 ? (finished - startedWith) / seconds : 0;
    final remaining = total - finished;
    final line =
        '[${(100 * finished / total).toStringAsFixed(1).padLeft(5)}%] '
        '${_group(finished)}/${_group(total)} levels  '
        '${rate.toStringAsFixed(1)}/s  '
        'ETA ${rate > 0 ? formatDuration(remaining / rate) : '--'}  '
        'failed $failures  fallback $fallbacks '
        '(${finished == 0 ? '0.00' : (100 * fallbacks / finished).toStringAsFixed(2)}%)  '
        'duplicates $duplicates  determinism $determinismChecked/$verifyDue'
        '${determinismFailed > 0 ? ' ($determinismFailed differ)' : ''}  '
        'workers $workerCount';
    if (tty) {
      stdout.write('\r$line   ');
    } else {
      stdout.writeln(line);
    }
  });

  maybeFinish();
  await done.future;
  timer.cancel();
  await signal?.cancel();
  for (final port in ports.values) {
    port.send(['stop']);
  }
  for (final isolate in isolates) {
    isolate.kill(priority: Isolate.beforeNextEvent);
  }
  inbox.close();
  await store.close();
  if (store.stopFile.existsSync()) store.stopFile.deleteSync();
  stdout.writeln();
  return RunSummary(
    interrupted: interrupted && queue.isNotEmpty,
    processed: finished - startedWith,
    failures: failures,
    fallbacks: fallbacks,
    duplicates: duplicates,
    seconds: watch.elapsedMilliseconds / 1000,
  );
}

String _group(int value) {
  final text = value.toString();
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) out.write(',');
    out.write(text[i]);
  }
  return out.toString();
}

/// The diagnostics written for a failing level.
Map<String, Object?> failureDetail(LevelResult r) {
  const bands = [
    'beginner',
    'easy',
    'intermediate',
    'advanced',
    'expert',
    'master',
  ];
  String band(int index) => index < 0 ? 'none' : bands[index];
  return {
    'level': r.level,
    'kind': 'failed',
    'failures': r.failures,
    'seed': r.seed,
    'requested': {
      'band': band(r.requested.band),
      'archetypeIndex': r.requested.archetype,
      'size': r.requested.size,
      'mechanics': mechanicName(r.requested.mechanics),
      'style': r.style,
    },
    'actual': {
      'band': band(r.actual.band),
      'archetypeIndex': r.actual.archetype,
      'size': r.actual.size,
      'mechanics': mechanicName(r.actual.mechanics),
      'difficulty': double.parse(r.difficulty.toStringAsFixed(2)),
      'hardestTier': r.hardestTier,
      'checkpoints': r.clues,
    },
    'fallback': r.fallback,
    'variant': r.variant,
    'attempts': r.attempts,
    'rejections': r.rejections,
    'milliseconds': r.milliseconds,
    'worker': r.worker,
  };
}

/// Measures how many levels per second [workers] isolates generate.
Future<double> benchmarkWorkers({
  required int workers,
  required List<int> levels,
}) async {
  final inbox = ReceivePort();
  final isolates = <Isolate>[];
  final ports = <SendPort>[];
  final ready = Completer<void>();
  final finished = Completer<void>();
  var readyCount = 0;
  var doneCount = 0;
  final slices = [
    for (var i = 0; i < workers; i++)
      [for (var j = i; j < levels.length; j += workers) levels[j]],
  ];
  final watch = Stopwatch();
  inbox.listen((message) {
    final m = message! as List;
    if (m[0] == 'ready') {
      ports.add(m[2]! as SendPort);
      if (++readyCount == workers) ready.complete();
    } else if (m[0] == 'bench') {
      if (++doneCount == workers) {
        watch.stop();
        finished.complete();
      }
    }
  });
  for (var i = 0; i < workers; i++) {
    isolates.add(await Isolate.spawn(_worker, [i, inbox.sendPort, false]));
  }
  await ready.future;
  watch.start();
  for (var i = 0; i < workers; i++) {
    ports[i].send(['bench', slices[i]]);
  }
  await finished.future;
  for (final isolate in isolates) {
    isolate.kill(priority: Isolate.immediate);
  }
  inbox.close();
  return levels.length / (watch.elapsedMilliseconds / 1000);
}
