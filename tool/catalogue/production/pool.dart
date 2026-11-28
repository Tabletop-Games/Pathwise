import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'candidate.dart';

/// Runs candidates. The coordinator keeps [capacity] of them in flight.
abstract interface class CandidateRunner {
  int get capacity;
  Future<CandidateOutcome> run(int level, int candidate);
  Future<void> close();
}

CandidateOutcome _guarded(
  int level,
  int candidate,
  bool strictBand,
  bool play,
) {
  try {
    return generateCandidate(
      level,
      candidate,
      strictBand: strictBand,
      play: play,
    );
  } on Object catch (error) {
    return CandidateOutcome(
      level: level,
      candidate: candidate,
      reasons: ['generation_error'],
      milliseconds: 0,
      rejections: {'generation_error: ${error.runtimeType}': 1},
    );
  }
}

/// Runs candidates one after another in this isolate. Used by tests and by
/// `--workers 0`.
final class InlineRunner implements CandidateRunner {
  InlineRunner({this.strictBand = true, this.play = true});

  final bool strictBand;
  final bool play;

  @override
  int get capacity => 1;

  @override
  Future<CandidateOutcome> run(int level, int candidate) async =>
      _guarded(level, candidate, strictBand, play);

  @override
  Future<void> close() async {}
}

void _worker(List<Object?> init) {
  final toMain = init[0]! as SendPort;
  final strictBand = init[1]! as bool;
  final play = init[2]! as bool;
  final inbox = ReceivePort();
  toMain.send(inbox.sendPort);
  inbox.listen((message) {
    final m = message! as List;
    if (m[0] == 'stop') {
      inbox.close();
      return;
    }
    final outcome = _guarded(m[2]! as int, m[3]! as int, strictBand, play);
    (m[4]! as SendPort).send([m[1], outcome.toMessage()]);
  });
}

final class _Task {
  _Task(this.id, this.level, this.candidate);
  final int id;
  final int level;
  final int candidate;
  final Completer<CandidateOutcome> done = Completer();
}

/// A pool of worker isolates. A worker that dies mid-task reports that
/// candidate as failed and is replaced.
final class IsolateRunner implements CandidateRunner {
  IsolateRunner._(this.capacity, this.strictBand, this.play);

  @override
  final int capacity;
  final bool strictBand;
  final bool play;

  final ReceivePort _inbox = ReceivePort();
  final List<Isolate?> _isolates = [];
  final List<SendPort?> _ports = [];
  final List<_Task?> _running = [];
  final Queue<int> _idle = Queue();
  final Queue<_Task> _queue = Queue();
  int _nextTask = 0;
  bool _closed = false;

  static Future<IsolateRunner> start(
    int workers, {
    bool strictBand = true,
    bool play = true,
  }) async {
    final runner = IsolateRunner._(workers, strictBand, play);
    await runner._boot();
    return runner;
  }

  Future<void> _boot() async {
    final ready = <Future<void>>[];
    _inbox.listen(_onMessage);
    for (var i = 0; i < capacity; i++) {
      _isolates.add(null);
      _ports.add(null);
      _running.add(null);
      ready.add(_spawn(i));
    }
    await Future.wait(ready);
  }

  final Map<int, Completer<void>> _ready = {};

  Future<void> _spawn(int index) async {
    final started = Completer<void>();
    _ready[index] = started;
    final errors = ReceivePort();
    final exit = ReceivePort();
    final handshake = ReceivePort();
    final isolate = await Isolate.spawn(
      _worker,
      [handshake.sendPort, strictBand, play],
      onError: errors.sendPort,
      onExit: exit.sendPort,
    );
    _isolates[index] = isolate;
    handshake.first.then((port) {
      _ports[index] = port as SendPort;
      _idle.add(index);
      started.complete();
      _dispatch();
    });
    void died() {
      errors.close();
      exit.close();
      handshake.close();
      if (_closed) return;
      final task = _running[index];
      _running[index] = null;
      _ports[index] = null;
      if (task != null && !task.done.isCompleted) {
        task.done.complete(
          CandidateOutcome(
            level: task.level,
            candidate: task.candidate,
            reasons: const ['worker_crash'],
            milliseconds: 0,
            rejections: const {'worker_crash': 1},
          ),
        );
      }
      _spawn(index);
    }

    // An uncaught error ends the isolate, which then reports its exit.
    errors.listen((_) {});
    exit.listen((_) => died());
    await started.future;
  }

  void _onMessage(Object? message) {
    final m = message! as List;
    final id = m[0]! as int;
    final index = _running.indexWhere((t) => t?.id == id);
    if (index < 0) return;
    final task = _running[index]!;
    _running[index] = null;
    _idle.add(index);
    task.done.complete(CandidateOutcome.fromMessage(m[1]! as List));
    _dispatch();
  }

  void _dispatch() {
    while (_idle.isNotEmpty && _queue.isNotEmpty) {
      final index = _idle.removeFirst();
      final port = _ports[index];
      if (port == null) continue;
      final task = _queue.removeFirst();
      _running[index] = task;
      port.send(['run', task.id, task.level, task.candidate, _inbox.sendPort]);
    }
  }

  @override
  Future<CandidateOutcome> run(int level, int candidate) {
    final task = _Task(_nextTask++, level, candidate);
    _queue.add(task);
    _dispatch();
    return task.done.future;
  }

  @override
  Future<void> close() async {
    _closed = true;
    for (final port in _ports) {
      port?.send(['stop']);
    }
    for (final isolate in _isolates) {
      isolate?.kill(priority: Isolate.beforeNextEvent);
    }
    _inbox.close();
  }
}
