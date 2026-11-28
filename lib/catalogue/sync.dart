import 'dart:async';

import 'bytes.dart';
import 'download.dart';
import 'repository.dart';

enum SyncPhase {
  /// Nothing to do right now.
  idle,

  /// Looking for the newest manifest.
  checking,

  /// A pack is downloading.
  downloading,

  /// A pack is needed and there is no connection. Retries on its own when the
  /// connection returns.
  waiting,

  /// The last attempt failed on every mirror.
  failed,

  /// Every published pack is installed.
  current,
}

/// What the background download is doing, for the UI.
final class SyncStatus {
  const SyncStatus(
    this.phase, {
    this.pack,
    this.received = 0,
    this.total = 0,
    this.message,
  });

  final SyncPhase phase;

  /// The pack being downloaded or waited for.
  final int? pack;
  final int received;
  final int total;
  final String? message;

  double? get fraction => total > 0 ? received / total : null;

  @override
  String toString() => 'SyncStatus(${phase.name}, pack: $pack, $received/$total)';
}

/// Keeps the player ahead of the installed levels by downloading the next pack
/// in the background.
///
/// It never touches the puzzle screen: downloads are asynchronous I/O and
/// verification takes a few milliseconds. At most one download runs at a time.
/// A failed attempt is not repeated until the connection returns, the player
/// asks, or [retryAfter] has passed.
final class CatalogueSync {
  CatalogueSync({
    required this.catalogue,
    required this.downloader,
    this.prefetchWindow = 2000,
    this.retryAfter = const Duration(minutes: 10),
    this.manifestMaxAge = const Duration(hours: 6),
    bool Function()? isOnline,
    DateTime Function()? now,
  }) : _isOnline = isOnline ?? (() => true),
       _now = now ?? DateTime.now;

  final PackCatalogue catalogue;
  final MirrorDownloader downloader;

  /// Download the next pack when this many levels or fewer remain.
  final int prefetchWindow;
  final Duration retryAfter;
  final Duration manifestMaxAge;
  final bool Function() _isOnline;
  final DateTime Function() _now;

  final StreamController<SyncStatus> _statuses = StreamController.broadcast();
  SyncStatus _status = const SyncStatus(SyncPhase.idle);
  Future<void>? _active;
  int? _wanted;
  DateTime? _lastFailure;
  DateTime? _manifestAt;
  bool _disposed = false;

  SyncStatus get status => _status;
  Stream<SyncStatus> get statuses => _statuses.stream;

  /// True while a download or manifest check is running.
  bool get busy => _active != null;

  void _set(SyncStatus status) {
    _status = status;
    if (!_disposed) _statuses.add(status);
  }

  /// Call when the player's level changes. Starts a download when the
  /// installed levels are running low.
  Future<void> prefetchFor(int level) {
    if (!catalogue.config.canDownload) return Future.value();
    final remaining = catalogue.installedThrough - level;
    if (remaining > prefetchWindow) return Future.value();
    final pack = catalogue.nextMissingPack;
    _wanted = pack;
    final failed = _lastFailure;
    if (failed != null && _now().difference(failed) < retryAfter) {
      return Future.value();
    }
    return _start();
  }

  /// Downloads whatever [level] needs, now. Used when the player reaches a
  /// level whose pack is missing and asks for it.
  Future<void> ensure(int level) {
    if (!catalogue.config.canDownload) return Future.value();
    if (catalogue.availability(level) == LevelAvailability.available) {
      return Future.value();
    }
    _wanted = catalogue.nextMissingPack;
    _lastFailure = null;
    return _start();
  }

  /// A manual retry.
  Future<void> retry() {
    if (!catalogue.config.canDownload) return Future.value();
    _wanted ??= catalogue.nextMissingPack;
    _lastFailure = null;
    return _start();
  }

  /// Call when the connection changes. Returning online resumes a download
  /// that was waiting or had failed.
  Future<void> connectivityChanged({required bool online}) {
    if (!online || _wanted == null || !catalogue.config.canDownload) {
      return Future.value();
    }
    if (catalogue.installedNumbers.contains(_wanted)) return Future.value();
    _lastFailure = null;
    return _start();
  }

  Future<void> _start() {
    final running = _active;
    if (running != null) return running;
    final run = _run().whenComplete(() => _active = null);
    _active = run;
    return run;
  }

  Future<void> _run() async {
    final wanted = _wanted;
    if (wanted == null) return;
    if (!_isOnline()) {
      _set(SyncStatus(SyncPhase.waiting, pack: wanted));
      return;
    }
    try {
      var known = catalogue.manifest;
      final stale =
          _manifestAt == null || _now().difference(_manifestAt!) > manifestMaxAge;
      if (known == null || known.entryNumbered(wanted) == null || stale) {
        _set(SyncStatus(SyncPhase.checking, pack: wanted));
        final signed = await downloader.fetchManifest();
        await catalogue.adopt(signed);
        _manifestAt = _now();
        known = catalogue.manifest;
      }
      final pack = catalogue.nextMissingPack;
      final entry = known?.entryNumbered(pack);
      if (entry == null) {
        _wanted = null;
        _set(const SyncStatus(SyncPhase.current));
        return;
      }
      _set(
        SyncStatus(SyncPhase.downloading, pack: pack, total: entry.bytes),
      );
      final bytes = await downloader.fetchPack(
        entry,
        onProgress: (received, total) => _set(
          SyncStatus(
            SyncPhase.downloading,
            pack: pack,
            received: received,
            total: total,
          ),
        ),
      );
      await catalogue.install(entry, bytes);
      _lastFailure = null;
      _wanted = null;
      _set(const SyncStatus(SyncPhase.idle));
    } on DownloadFailure catch (error) {
      _lastFailure = _now();
      _set(SyncStatus(SyncPhase.failed, pack: wanted, message: '$error'));
    } on CatalogueFormatException catch (error) {
      _lastFailure = _now();
      _set(SyncStatus(SyncPhase.failed, pack: wanted, message: error.message));
    } on Object catch (error) {
      _lastFailure = _now();
      _set(SyncStatus(SyncPhase.failed, pack: wanted, message: '$error'));
    }
  }

  void dispose() {
    _disposed = true;
    _statuses.close();
  }
}
