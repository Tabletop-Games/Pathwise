import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../persistence/page_files.dart';
import '../persistence/save_pages.dart';
import '../persistence/theme_mastery_save.dart';
import 'cloud_save_format.dart';
import 'cloud_save_provider.dart';
import 'key_value_store.dart';

/// Shown on the Settings screen and in the sync-conflict dialog.
enum CloudSyncStatus {
  unsupported,
  signedOut,
  idle,
  syncing,
  waitingForNetwork,
  conflict,
  damaged,
  error,
}

/// Both copies, summarised, for the player's decision.
final class SyncChoice {
  const SyncChoice({
    required this.device,
    required this.cloud,
    required this.remote,
  });
  final SaveSummary device;
  final SaveSummary cloud;
  final CloudEnvelope remote;
}

typedef SnapshotSource = Map<String, dynamic> Function();
typedef ApplySnapshot = Future<bool> Function(Map<String, dynamic> payload);

/// Keeps the device save and the Play Games saved game in step.
///
/// Guarantees:
/// * One pass runs at a time. Passes are serialized.
/// * Uploads carry a revision. A concurrent cloud write is detected by the
///   provider and the pass re-plans against the newer copy.
/// * The last agreed state is persisted, so a pass interrupted by process
///   death re-runs safely: nothing is double-applied because planning compares
///   digests, not history.
/// * Whatever a pass replaces on this device is first saved as a backup.
/// * Economy that differs on both sides is never merged automatically; the
///   player chooses.
///
/// These guarantees are the best a client-managed save can give. It is not a
/// transactional ledger. See https://tabletop-games.github.io/Pathwise/engineering/cloud-saves/.
class CloudSyncService extends ChangeNotifier {
  CloudSyncService({
    PageFiles? backupFiles,
    required CloudSaveProvider provider,
    required KeyValueStore store,
    required String prefix,
    required SnapshotSource snapshot,
    required ApplySnapshot apply,
    required bool Function() isOnline,
    bool Function()? isDeviceSaveReadable,
    this.saveName = 'pathwise-progress-v1',
    this.providerName = 'Google Play Games',
    DateTime Function()? now,
    this.debounce = const Duration(seconds: 20),
    this.urgentDelay = const Duration(seconds: 2),
    this.retryDelays = const [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(minutes: 2),
      Duration(minutes: 5),
    ],
  }) : _backupFiles = backupFiles ?? PageFiles('campaign-backup'),
       _provider = provider,
       _store = store,
       _prefix = prefix,
       _snapshot = snapshot,
       _apply = apply,
       _isOnline = isOnline,
       _isDeviceSaveReadable = isDeviceSaveReadable,
       _now = now ?? DateTime.now;

  final CloudSaveProvider _provider;
  final KeyValueStore _store;
  final String _prefix;
  final SnapshotSource _snapshot;
  final ApplySnapshot _apply;
  final bool Function() _isOnline;
  final bool Function()? _isDeviceSaveReadable;
  bool get deviceSaveReadable => _isDeviceSaveReadable?.call() ?? true;
  final DateTime Function() _now;
  final String saveName;

  /// Shown to the player, for example "Google Play Games".
  final String providerName;
  final Duration debounce;
  final Duration urgentDelay;
  final List<Duration> retryDelays;

  CloudSyncStatus _status = CloudSyncStatus.signedOut;
  CloudSyncStatus get status => _status;
  bool _signedIn = false;
  bool get signedIn => _signedIn;
  DateTime? _lastSynced;
  DateTime? get lastSynced => _lastSynced;
  String? _message;
  String? get message => _message;
  SyncChoice? _choice;
  SyncChoice? get choice => _choice;
  bool _hasBackup = false;
  bool get hasBackup => _hasBackup;

  CloudBase? _base;
  Timer? _timer;
  int _retry = 0;
  bool _disposed = false;
  Future<void> _lane = Future<void>.value();

  String get _baseKey => '$_prefix.base.v1';
  String get _syncedKey => '$_prefix.synced.v1';
  String get _backupKey => '$_prefix.backup.v1';
  String get _optOutKey => '$_prefix.optout.v1';

  /// Set by "Stop cloud sync on this device". Play Games has no sign-out call,
  /// so the app keeps its own switch until the player signs in again.
  bool _optedOut = false;
  bool get optedOut => _optedOut;

  /// Purchases of consumables require a recoverable account and a successful
  /// sync that is not waiting on a player decision.
  bool get readyForConsumablePurchase =>
      deviceSaveReadable &&
      _signedIn &&
      _status == CloudSyncStatus.idle &&
      _lastSynced != null &&
      _choice == null;

  Future<void> start() => _lock(() async {
    _base = await _loadBase();
    _lastSynced = await _loadSynced();
    _hasBackup = (await _store.getString(_backupKey)) != null;
    _optedOut = (await _store.getString(_optOutKey)) == '1';
    if (!_provider.supported) {
      _set(CloudSyncStatus.unsupported);
      return;
    }
    if (_optedOut) {
      _signedIn = false;
      _set(CloudSyncStatus.signedOut);
      return;
    }
    try {
      _signedIn = await _provider.currentAccount() != null;
    } on CloudUnavailable {
      _signedIn = false;
    }
    _set(_signedIn ? CloudSyncStatus.idle : CloudSyncStatus.signedOut);
    if (_signedIn) scheduleSync(urgent: true);
  });

  /// Called after every persisted local change. Economy changes sync quickly;
  /// progress such as an unfinished route waits for the debounce window.
  void localChanged(Map<String, dynamic> payload) {
    if (_disposed ||
        !_provider.supported ||
        !_signedIn ||
        _optedOut ||
        _choice != null ||
        _status == CloudSyncStatus.damaged) {
      return;
    }
    final economyChanged =
        _base == null || economyDigest(payload) != _base!.economy;
    scheduleSync(urgent: economyChanged);
  }

  void scheduleSync({required bool urgent}) {
    if (_disposed ||
        !_provider.supported ||
        _choice != null ||
        _status == CloudSyncStatus.damaged) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(urgent ? urgentDelay : debounce, () => unawaited(syncNow()));
  }

  /// Runs one serialized pass. Returns true when the device and cloud agree.
  Future<bool> syncNow() => _lock(_run);

  /// Required before a consumable purchase: sign in, then sync successfully.
  Future<bool> prepareForPurchase() async {
    if (!_signedIn) return false;
    final synced = await syncNow();
    return synced && _choice == null;
  }

  Future<void> signIn() => _lock(() async {
    if (!_provider.supported || _disposed) return;
    _optedOut = false;
    await _store.remove(_optOutKey);
    _set(CloudSyncStatus.syncing);
    try {
      final account = await _provider.signIn();
      _signedIn = account != null;
      if (!_signedIn) {
        _message = null;
        _set(CloudSyncStatus.signedOut);
        return;
      }
      _message = null;
      await _run();
    } on CloudAuthFailed {
      _message = 'Google Play Games sign-in did not complete. Try again.';
      _set(CloudSyncStatus.error);
    } on CloudUnavailable {
      _message = 'Google Play Games is unavailable right now.';
      _set(CloudSyncStatus.error);
    }
  });

  /// Stops syncing on this device. The device copy stays. The next sign-in
  /// compares it with that account's cloud save and asks before replacing it.
  Future<void> signOut() => _lock(() async {
    _timer?.cancel();
    _optedOut = true;
    await _store.setString(_optOutKey, '1');
    await _provider.signOut();
    _signedIn = false;
    _choice = null;
    _message = null;
    _base = null;
    await _store.remove(_baseKey);
    _set(CloudSyncStatus.signedOut);
  });

  /// Applies the player's choice after a conflict.
  Future<void> resolveChoice({required bool keepDevice}) async {
    await _lock(() async {
      final choice = _choice;
      if (choice == null || !deviceSaveReadable) return;
      try {
        if (keepDevice) {
          // The cloud copy is about to be overwritten. Keep it on the device.
          await _backup(choice.remote.encode(), choice.remote.payload);
          final before = _snapshot();
          final merged = preserveMastery(before, choice.remote.payload);
          if (!identical(before, merged) && !await _apply(merged)) {
            _message = 'Could not save upgrades on this device.';
            _set(CloudSyncStatus.error);
            return;
          }
          final local = _snapshot();
          final rev = _nextRevision(choice.remote);
          final committed = await _writeCloud(local, rev);
          if (committed) {
            _choice = null;
            await _markSynced(rev, local, await _accountKey());
            _finish();
          } else if (_status != CloudSyncStatus.error) {
            _message = 'Cloud sync is busy. It will try again.';
            _set(CloudSyncStatus.error);
          }
        } else {
          final applied = await _adoptRemote(choice.remote);
          if (applied) {
            _choice = null;
            _finish();
          } else {
            _message = 'Could not save restored progress on this device.';
            _set(CloudSyncStatus.error);
          }
        }
      } on CloudAuthFailed {
        _message =
            'Sign in to Google Play Games again to keep your progress synced.';
        _signedIn = false;
        _set(CloudSyncStatus.error);
      } on CloudUnavailable {
        _message = 'Cloud sync failed. Your progress is saved on this device.';
        _set(
          _isOnline()
              ? CloudSyncStatus.error
              : CloudSyncStatus.waitingForNetwork,
        );
      }
    });
  }

  /// Replaces this device's save with the cloud save, after backing up.
  Future<void> restoreFromCloud() => _lock(() async {
    try {
      CloudFetch fetch = await _provider.fetch(saveName);
      for (var attempt = 0; attempt < 3 && fetch.conflict; attempt++) {
        await _resolveFetch(fetch);
        fetch = await _provider.fetch(saveName);
      }
      if (fetch.conflict) {
        _message = 'Cloud sync is busy. It will try again.';
        _set(CloudSyncStatus.error);
        return;
      }
      final remote = await _decodeOrNull(fetch.bytes);
      if (remote == null) {
        _message = 'There is no cloud save for this account yet.';
        _set(CloudSyncStatus.idle);
        return;
      }
      if (await _adoptRemote(remote)) {
        _finish();
      } else {
        _message = 'Could not save restored progress on this device.';
        _set(CloudSyncStatus.error);
      }
    } on CorruptSave {
      _message = 'Your cloud save could not be read. Your device copy is safe.';
      _set(CloudSyncStatus.damaged);
    } on CloudAuthFailed {
      _message =
          'Sign in to Google Play Games again to keep your progress synced.';
      _signedIn = false;
      _set(CloudSyncStatus.error);
    } on CloudUnavailable {
      _message = 'Cloud sync failed. Your progress is saved on this device.';
      _set(
        _isOnline() ? CloudSyncStatus.error : CloudSyncStatus.waitingForNetwork,
      );
    }
  });

  /// Restores the device copy that the last replacement backed up.
  Future<void> restoreBackup() => _lock(() async {
    final text = await _store.getString(_backupKey);
    if (text == null) return;
    final CloudEnvelope envelope;
    try {
      envelope = CloudEnvelope.decode(base64Decode(text));
      await hydratePages(envelope.payload, _backupFiles.read);
    } on Object {
      _message = 'The backup couldn’t be read. Your current save was kept.';
      _set(CloudSyncStatus.error);
      return;
    }
    if (!await _apply(envelope.payload)) {
      _message = 'Could not save restored progress on this device.';
      _set(CloudSyncStatus.error);
      return;
    }
    _hasBackup = false;
    await _store.remove(_backupKey);
    scheduleSync(urgent: true);
  });

  /// Used only after the cloud save could not be read. Writes this device's
  /// save over the unreadable one.
  Future<void> replaceDamagedCloudSave() => _lock(() async {
    if (!deviceSaveReadable) return;
    final local = _snapshot();
    final rev = (_base?.revision ?? 0) + 1;
    if (await _writeCloud(local, rev)) {
      await _markSynced(rev, local, await _accountKey());
      _finish();
    }
  });

  Future<T> _lock<T>(Future<T> Function() task) {
    final result = _lane.then((_) => task());
    _lane = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<bool> _run() async {
    if (_disposed || !_provider.supported) return false;
    if (!deviceSaveReadable) {
      _message =
          'This device’s save couldn’t be read. You can restore a cloud save.';
      _set(_signedIn ? CloudSyncStatus.idle : CloudSyncStatus.signedOut);
      return false;
    }
    if (_choice != null) {
      _set(CloudSyncStatus.conflict);
      return false;
    }
    if (_status == CloudSyncStatus.damaged) return false;
    if (_optedOut) {
      _set(CloudSyncStatus.signedOut);
      return false;
    }
    if (!_isOnline()) {
      _set(CloudSyncStatus.waitingForNetwork);
      _scheduleRetry();
      return false;
    }
    _timer?.cancel();
    _set(CloudSyncStatus.syncing);
    try {
      final account = await _provider.currentAccount();
      _signedIn = account != null;
      if (account == null) {
        _set(CloudSyncStatus.signedOut);
        return false;
      }
      final accountKey = digestOf(account);
      var base = _base;
      if (base != null && base.account != accountKey) base = null;
      _base = base;

      for (var attempt = 0; attempt < 3; attempt++) {
        final fetch = await _provider.fetch(saveName);
        if (fetch.conflict) {
          // Another device wrote while this one was reading. Keep the device's
          // view as a backup, then let the cloud's copy win and re-plan.
          await _resolveFetch(fetch);
          continue;
        }
        final CloudEnvelope? remote;
        try {
          remote = await _decodeOrNull(fetch.bytes);
        } on CorruptSave {
          _message =
              'Your cloud save could not be read. Your device copy is safe.';
          _set(CloudSyncStatus.damaged);
          return false;
        }
        if (accountKey != await _accountKey()) throw const CloudUnavailable();
        final local = _snapshot();
        final plan = planSync(base: _base, local: local, remote: remote);
        switch (plan) {
          case PlanNone():
            await _markSynced(_base!.revision, local, accountKey);
            return _finish();
          case PlanUpload(payload: final outgoing):
            final payload = preserveMastery(
              outgoing,
              remote?.payload ?? const {},
            );
            if (!identical(payload, outgoing) && !await _apply(payload)) {
              _message = 'Could not save upgrades on this device.';
              _set(CloudSyncStatus.error);
              return false;
            }
            final rev = _nextRevision(remote);
            if (await _writeCloud(payload, rev)) {
              await _markSynced(rev, payload, accountKey);
              return _finish();
            }
          case PlanApply(payload: final incoming, :final upload):
            final payload = preserveMastery(
              preserveMastery(incoming, local),
              remote?.payload ?? const {},
            );
            if (!_sameSave(local, payload)) {
              await _backupIfReplacing(local, payload);
              if (!await _apply(payload)) {
                _message = 'Could not save synced progress on this device.';
                _set(CloudSyncStatus.error);
                return false;
              }
            }
            final after = _snapshot();
            if (upload || !identical(incoming, payload)) {
              final rev = _nextRevision(remote);
              if (await _writeCloud(after, rev)) {
                await _markSynced(rev, after, accountKey);
                return _finish();
              }
            } else if (remote != null) {
              await _markSynced(remote.revision, after, accountKey);
              return _finish();
            }
          case PlanAskUser():
            if (remote == null) {
              throw StateError('a player choice needs a cloud save');
            }
            _choice = SyncChoice(
              device: SaveSummary.of(local, _now().millisecondsSinceEpoch),
              cloud: SaveSummary.of(remote.payload, remote.savedAt),
              remote: remote,
            );
            _message = 'Your device and the cloud have different progress.';
            _set(CloudSyncStatus.conflict);
            return false;
        }
      }
      _message = 'Cloud sync is busy. It will try again.';
      _set(CloudSyncStatus.error);
      _scheduleRetry();
      return false;
    } on CloudAuthFailed {
      _message =
          'Sign in to Google Play Games again to keep your progress synced.';
      _set(CloudSyncStatus.error);
      _signedIn = false;
      return false;
    } on CloudUnavailable catch (error) {
      _message = error.reason == 'offline' || error.reason == 'timeout'
          ? 'Could not reach Google Play Games. Your progress is saved on this device.'
          : 'Cloud sync failed. Your progress is saved on this device.';
      _set(
        _isOnline() ? CloudSyncStatus.error : CloudSyncStatus.waitingForNetwork,
      );
      _scheduleRetry();
      return false;
    }
  }

  bool _finish() {
    _retry = 0;
    _message = null;
    _set(CloudSyncStatus.idle);
    return true;
  }

  int _nextRevision(CloudEnvelope? remote) {
    final baseRevision = _base?.revision ?? 0;
    final cloudRevision = remote?.revision ?? 0;
    return (baseRevision > cloudRevision ? baseRevision : cloudRevision) + 1;
  }

  Future<bool> _writeCloud(Map<String, dynamic> payload, int revision) async {
    final envelope = CloudEnvelope.wrap(
      payload,
      revision: revision,
      savedAt: _now().millisecondsSinceEpoch,
    );
    final bytes = envelope.encode();
    if (bytes.length > cloudSaveMaxBytes) {
      _message = 'Your progress is too large to sync.';
      _set(CloudSyncStatus.error);
      return false;
    }
    // Publish immutable dependencies first. Only the root advances progress.
    final pages = pagesOf(payload);
    if (pages.isNotEmpty) {
      final account = await _provider.currentAccount();
      if (account == null) throw const CloudUnavailable();
      if (account != _pageAccount) {
        _remoteHashes.clear();
        _pageAccount = account;
      }
      for (final page in pages.values.cast<SavePage>()) {
        if (_remoteHashes.contains(page.hash)) continue;
        if (account != await _provider.currentAccount())
          throw const CloudUnavailable();
        final upload = await _provider.commit(
          '$saveName-p-${page.hash}',
          page.bytes,
          'Pathwise campaign',
        );
        if (!upload.committed)
          await _provider.resolve(upload.conflictId!, page.bytes);
        _remoteHashes.add(page.hash);
      }
      if (account != await _provider.currentAccount())
        throw const CloudUnavailable();
    }
    final result = await _provider.commit(saveName, bytes, 'Pathwise progress');
    if (result.committed) return true;
    // Another device wrote between our read and this write. Keep the cloud's
    // copy and let the next attempt plan against it.
    await _provider.resolve(
      result.conflictId!,
      result.conflictRemote ?? const [],
    );
    return false;
  }

  // Play may report two snapshots before the ordinary device/cloud plan.
  // Back up the displaced snapshot and keep its permanent cosmetic unlocks.
  Future<void> _resolveFetch(CloudFetch fetch) async {
    final displaced = fetch.conflictLocal ?? const [];
    await _backup(displaced);
    final bytes = fetch.conflictRemote ?? const [];
    if (displaced.isNotEmpty && bytes.isNotEmpty) {
      final remote = CloudEnvelope.decode(bytes);
      final local = CloudEnvelope.decode(displaced);
      final merged = preserveMastery(remote.payload, local.payload);
      if (!identical(merged, remote.payload)) {
        final updated = CloudEnvelope.wrap(
          merged,
          revision: _nextRevision(
            local.revision > remote.revision ? local : remote,
          ),
          savedAt: _now().millisecondsSinceEpoch,
        ).encode();
        if (updated.length > cloudSaveMaxBytes) throw const CloudUnavailable();
        return _provider.resolve(fetch.conflictId!, updated);
      }
    }
    return _provider.resolve(fetch.conflictId!, bytes);
  }

  Future<bool> _adoptRemote(CloudEnvelope remote) async {
    final local = _snapshot();
    final payload = preserveMastery(
      remote.payload,
      deviceSaveReadable ? local : const {},
    );
    if (!deviceSaveReadable || !_sameSave(local, payload)) {
      if (deviceSaveReadable) await _backupIfReplacing(local, payload);
      if (!await _apply(payload)) return false;
    }
    final after = _snapshot();
    var revision = remote.revision;
    if (!identical(payload, remote.payload)) {
      revision = _nextRevision(remote);
      if (!await _writeCloud(after, revision)) return false;
    }
    await _markSynced(revision, after, await _accountKey());
    return true;
  }

  Future<void> _backupIfReplacing(
    Map<String, dynamic> local,
    Map<String, dynamic> incoming,
  ) async {
    if (isFreshSave(local)) return;
    if (economyDigest(local) == economyDigest(incoming) &&
        digestOf(local) == digestOf(incoming)) {
      return;
    }
    await _backup(
      CloudEnvelope.wrap(
        local,
        // The envelope needs a positive revision. Backups are never uploaded.
        revision: _base?.revision ?? 1,
        savedAt: _now().millisecondsSinceEpoch,
      ).encode(),
      local,
    );
  }

  final PageFiles _backupFiles;
  Future<void> _backup(List<int> bytes, [Map<String, dynamic>? payload]) async {
    if (bytes.isEmpty) return;
    try {
      payload ??= (await _decodeOrNull(bytes))!.payload;
      await _backupFiles.stage(payload);
    } on Object {
      throw const CloudUnavailable('backup failed');
    }
    await _store.setString(_backupKey, base64Encode(bytes));
    await _backupFiles.prune(payload);
    _hasBackup = true;
  }

  bool _sameSave(Map<String, dynamic> a, Map<String, dynamic> b) =>
      digestOf(a) == digestOf(b);

  Future<void> _markSynced(
    int revision,
    Map<String, dynamic> payload,
    String account,
  ) async {
    final base = CloudBase(
      revision: revision,
      economy: economyDigest(payload),
      payloadDigest: digestOf(payload),
      account: account,
    );
    _base = base;
    _lastSynced = _now();
    await _store.setString(_baseKey, jsonEncode(base.toJson()));
    await _store.setString(
      _syncedKey,
      _lastSynced!.millisecondsSinceEpoch.toString(),
    );
  }

  Future<String> _accountKey() async {
    final account = await _provider.currentAccount();
    return digestOf(account ?? '');
  }

  void _scheduleRetry() {
    if (_disposed) return;
    final index = _retry.clamp(0, retryDelays.length - 1);
    _retry++;
    _timer?.cancel();
    _timer = Timer(retryDelays[index], () => unawaited(syncNow()));
  }

  String? _pageAccount;
  final _remoteHashes = <String>{};

  Future<CloudEnvelope?> _decodeOrNull(List<int>? bytes) async {
    _remoteHashes.clear();
    if (bytes == null || bytes.isEmpty) return null;
    final envelope = CloudEnvelope.decode(bytes);
    if (envelope.payload['schemaVersion'] != pagedSchema) return envelope;
    final account = await _provider.currentAccount();
    if (account == null) throw const CloudUnavailable();
    final cached = <String, Uint8List>{
      if (deviceSaveReadable)
        for (final page in pagesOf(_snapshot()).values.cast<SavePage>())
          page.hash: page.bytes,
    };
    try {
      await hydratePages(envelope.payload, (hash) async {
        if (cached[hash] case final data?) return data;
        final fetch = await _provider.fetch('$saveName-p-$hash');
        for (final candidate in [
          fetch.bytes,
          fetch.conflictRemote,
          fetch.conflictLocal,
        ]) {
          if (candidate == null || candidate.length > cloudSaveMaxBytes)
            continue;
          final page = SavePage(Uint8List.fromList(candidate));
          if (page.hash != hash) continue;
          if (fetch.conflict)
            await _provider.resolve(fetch.conflictId!, page.bytes);
          return cached[hash] = page.bytes;
        }
        throw const CorruptSave('Missing or damaged campaign page');
      });
    } on FormatException {
      throw const CorruptSave('Invalid campaign index');
    }
    if (account != await _provider.currentAccount())
      throw const CloudUnavailable();
    _pageAccount = account;
    _remoteHashes.addAll(
      pagesOf(envelope.payload).values.cast<SavePage>().map((p) => p.hash),
    );
    return envelope;
  }

  Future<CloudBase?> _loadBase() async {
    final text = await _store.getString(_baseKey);
    if (text == null) return null;
    try {
      return CloudBase.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<DateTime?> _loadSynced() async {
    final text = await _store.getString(_syncedKey);
    final ms = text == null ? null : int.tryParse(text);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  void _set(CloudSyncStatus value) {
    if (_disposed) return;
    _status = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
