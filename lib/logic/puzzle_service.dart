import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'engine/spec.dart';
import 'puzzle.dart';
import 'puzzle_generator.dart';

/// Lets a build be stopped when nobody needs its board any more.
class CancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get cancelled => _cancelled;

  /// Registers what to do on cancellation. Runs at once if already cancelled.
  set onCancel(void Function() action) {
    _onCancel = action;
    if (_cancelled) action();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Thrown by a build that was cancelled before it finished.
final class PuzzleCancelled implements Exception {
  const PuzzleCancelled();
  @override
  String toString() => 'PuzzleCancelled';
}

/// Builds one board. Tests replace it with a fake.
typedef PuzzleBuilder =
    Future<VerifiedPuzzle> Function(PuzzleSpec spec, CancelToken token);

/// Generates boards off the UI isolate, remembers the ones already built and
/// merges duplicate requests.
///
/// - [load] returns a remembered board, joins a build that is already running
///   for the same spec, or starts one.
/// - [prefetch] builds a board nobody is waiting for yet. At most one prefetch
///   runs at a time, and a [load] never waits behind it.
/// - [retain] cancels running prefetches that are no longer wanted, so an
///   abandoned board does not keep a core busy.
///
/// The cache holds at most [capacity] boards, least recently used first out.
/// Boards are pure functions of their spec, so caching cannot change a result.
class PuzzleService {
  PuzzleService({PuzzleBuilder? builder, this.capacity = 24})
    : _builder = builder ?? _buildInIsolate;

  final PuzzleBuilder _builder;
  final int capacity;
  final LinkedHashMap<String, VerifiedPuzzle> _ready = LinkedHashMap();
  final Map<String, _Build> _running = {};
  final List<PuzzleSpec> _queued = [];
  int _builds = 0;

  /// How many boards were actually built, as opposed to served from memory or
  /// joined. For tests and tools.
  int get builds => _builds;
  int get cached => _ready.length;
  int get running => _running.length;

  bool has(PuzzleSpec spec) => _ready.containsKey(spec.key);

  Future<VerifiedPuzzle> load(PuzzleSpec spec) {
    final key = spec.key;
    final board = _ready.remove(key);
    if (board != null) {
      _ready[key] = board;
      return Future.value(board);
    }
    final active = _running[key];
    if (active != null) {
      active.wanted = true;
      return active.future;
    }
    _queued.removeWhere((queued) => queued.key == key);
    return _start(spec, wanted: true).future;
  }

  /// Builds [spec] in the background when no other prefetch is running.
  void prefetch(PuzzleSpec spec) {
    final key = spec.key;
    if (_ready.containsKey(key) || _running.containsKey(key)) return;
    if (_queued.any((queued) => queued.key == key)) return;
    _queued.add(spec);
    _drain();
  }

  /// Cancels every running prefetch whose spec is not in [keep], and forgets
  /// queued prefetches that are not in it either. Builds someone is waiting
  /// for are never cancelled.
  void retain(Iterable<PuzzleSpec> keep) {
    final keys = {for (final spec in keep) spec.key};
    _queued.removeWhere((spec) => !keys.contains(spec.key));
    for (final entry in _running.entries.toList()) {
      if (keys.contains(entry.key) || entry.value.wanted) continue;
      entry.value.token.cancel();
    }
  }

  void _drain() {
    if (_queued.isEmpty) return;
    if (_running.values.any((build) => !build.wanted)) return;
    final spec = _queued.removeAt(0);
    unawaited(
      _start(spec, wanted: false).future.then<void>((_) {}, onError: (_) {}),
    );
  }

  _Build _start(PuzzleSpec spec, {required bool wanted}) {
    final build = _Build(wanted: wanted);
    final key = spec.key;
    _running[key] = build;
    _builds++;
    build.future = _builder(spec, build.token).then(
      (board) {
        _running.remove(key);
        _ready.remove(key);
        _ready[key] = board;
        while (_ready.length > capacity) {
          _ready.remove(_ready.keys.first);
        }
        _drain();
        return board;
      },
      onError: (Object error, StackTrace stack) {
        _running.remove(key);
        _drain();
        throw error;
      },
    );
    return build;
  }
}

class _Build {
  _Build({required this.wanted});

  bool wanted;
  final CancelToken token = CancelToken();
  late final Future<VerifiedPuzzle> future;
}

void _entry((SendPort, PuzzleSpec) message) {
  try {
    message.$1.send(generatePuzzle(message.$2));
  } catch (error) {
    message.$1.send(<String>['error', '$error']);
  }
}

/// Runs the generator in its own isolate, which [token] can kill.
Future<VerifiedPuzzle> _buildInIsolate(
  PuzzleSpec spec,
  CancelToken token,
) async {
  final port = ReceivePort();
  final done = Completer<VerifiedPuzzle>();
  final isolate = await Isolate.spawn<(SendPort, PuzzleSpec)>(_entry, (
    port.sendPort,
    spec,
  ), debugName: 'pathwise-puzzle-${spec.id}');
  token.onCancel = () {
    isolate.kill(priority: Isolate.immediate);
    port.close();
    if (!done.isCompleted) done.completeError(const PuzzleCancelled());
  };
  port.listen((message) {
    port.close();
    isolate.kill();
    if (done.isCompleted) return;
    if (message is VerifiedPuzzle) {
      done.complete(message);
    } else {
      done.completeError(StateError('Puzzle generation failed: $message'));
    }
  });
  return done.future;
}
