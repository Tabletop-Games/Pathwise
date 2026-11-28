import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../logic/puzzle.dart';
import 'bytes.dart';
import 'config.dart';
import 'download.dart';
import 'manifest.dart';
import 'pack.dart';
import 'pack_store.dart';
import 'versions.dart';

/// Whether a campaign level can be played now.
enum LevelAvailability {
  /// The pack is installed.
  available,

  /// The pack is published and has not been downloaded yet.
  needsDownload,

  /// Nothing known to the app contains this level yet.
  notPublished,
}

/// Raised when a level's board cannot be provided. It is a state to explain to
/// the player, never a reason to generate a different board.
final class LevelUnavailable implements Exception {
  const LevelUnavailable(this.level, this.availability, [this.detail]);

  final int level;
  final LevelAvailability availability;
  final String? detail;

  @override
  String toString() =>
      'Level $level is unavailable (${availability.name})'
      '${detail == null ? '' : ': $detail'}';
}

/// The source of campaign boards. A level has one board, forever.
abstract interface class CampaignCatalogue {
  /// The last level of the unbroken run of installed levels starting at 1.
  int get installedThrough;

  LevelAvailability availability(int level);

  /// The certified board of [level], decoded from its pack. Throws
  /// [LevelUnavailable] when the pack is missing.
  Future<VerifiedPuzzle> load(int level);
}

/// Called with an asset path, returns its bytes or null when it is not
/// bundled.
typedef AssetLoader = Future<Uint8List?> Function(String path);

/// Campaign boards from packs: bundled with the app, or downloaded and
/// installed in a [PackStore].
///
/// Loading a level reads one record from a pack held in memory. It never runs
/// the generator.
final class PackCatalogue implements CampaignCatalogue {
  PackCatalogue({
    required this.config,
    required this.store,
    required this.assets,
    this.assetFolder = 'assets/catalogue',
    this.requireProduction = false,
    this.readerCache = 4,
  });

  final CatalogueConfig config;
  final PackStore store;
  final AssetLoader assets;
  final String assetFolder;

  /// Refuses any manifest or pack that is not production-certified.
  final bool requireProduction;
  final int readerCache;

  SignedManifest? _bundled;
  SignedManifest? _stored;
  final Set<int> _bundledNumbers = {};
  final Set<int> _installedNumbers = {};
  final LinkedHashMap<int, PackReader> _readers = LinkedHashMap();
  final StreamController<void> _changes = StreamController.broadcast();
  bool _opened = false;

  /// Fires after packs or the manifest change.
  Stream<void> get changes => _changes.stream;

  /// The newest verified manifest, bundled or downloaded.
  Manifest? get manifest {
    final a = _bundled?.manifest;
    final b = _stored?.manifest;
    if (a == null) return b;
    if (b == null) return a;
    return b.catalogueVersion >= a.catalogueVersion ? b : a;
  }

  /// True when the app has a catalogue it may play from.
  bool get ready => manifest != null && _bundledNumbers.isNotEmpty;

  Set<int> get installedNumbers => {..._bundledNumbers, ..._installedNumbers};

  /// Reads the bundled manifest and the downloaded packs. Safe to call twice.
  Future<void> open() async {
    if (_opened) return;
    _opened = true;
    final manifestBytes = await assets('$assetFolder/manifest.json');
    final signatureBytes = await assets('$assetFolder/manifest.sig');
    if (manifestBytes != null && signatureBytes != null) {
      final signed = verifyManifest(manifestBytes, signatureBytes, config.keys);
      _requireChannel(signed.manifest);
      _bundled = signed;
      for (final pack in signed.manifest.packs) {
        if (await assets('$assetFolder/${pack.file}') != null) {
          _bundledNumbers.add(pack.number);
        }
      }
    }
    final saved = await store.readManifest();
    if (saved != null) {
      try {
        final signed = verifyManifest(saved.$1, saved.$2, config.keys);
        _requireChannel(signed.manifest);
        _requireConsistent(signed.manifest);
        _stored = signed;
      } on CatalogueFormatException {
        // A stored manifest that no longer verifies is ignored; the bundled
        // one still describes the bundled packs.
      }
    }
    _installedNumbers
      ..clear()
      ..addAll(await store.installed());
    _installedNumbers.removeWhere((n) => manifest?.entryNumbered(n) == null);
  }

  void _requireChannel(Manifest manifest) {
    if (requireProduction && !manifest.isProduction) {
      throw const CatalogueFormatException(
        'A development catalogue cannot be used in this build',
      );
    }
  }

  void _requireConsistent(Manifest next) {
    final current = _bundled?.manifest;
    if (current == null) return;
    if (next.packSize != current.packSize) {
      throw const CatalogueFormatException('Pack size changed');
    }
    for (final pack in current.packs) {
      if (next.entryNumbered(pack.number) != pack) {
        throw const CatalogueFormatException(
          'A published pack was changed. Packs are immutable.',
        );
      }
    }
  }

  /// Accepts a freshly verified manifest from the network. Returns false when
  /// it is older than the one in use. Throws when it contradicts a pack that
  /// was already published, because packs never change.
  Future<bool> adopt(SignedManifest signed) async {
    _requireChannel(signed.manifest);
    final known = manifest;
    if (known != null) {
      if (signed.manifest.catalogueVersion < known.catalogueVersion) {
        return false;
      }
      if (known.packSize != signed.manifest.packSize) {
        throw const CatalogueFormatException('Pack size changed');
      }
      for (final pack in known.packs) {
        if (signed.manifest.entryNumbered(pack.number) != pack) {
          throw const CatalogueFormatException(
            'A published pack was changed. Packs are immutable.',
          );
        }
      }
    }
    _requireConsistent(signed.manifest);
    await store.writeManifest(signed.bytes, signed.signatureFile);
    _stored = signed;
    _changes.add(null);
    return true;
  }

  /// Verifies and installs a downloaded pack in one atomic step.
  Future<void> install(PackEntry entry, Uint8List bytes) async {
    final known = manifest;
    if (known == null || known.entryNumbered(entry.number) != entry) {
      throw const CatalogueFormatException('Pack is not in the manifest');
    }
    final reader = verifyPack(entry, bytes, manifest: known);
    await store.install(entry.number, bytes);
    _installedNumbers.add(entry.number);
    _remember(entry.number, reader);
    _changes.add(null);
  }

  /// Removes a downloaded pack, for example when the player frees space.
  Future<void> uninstall(int number) async {
    if (_bundledNumbers.contains(number)) return;
    await store.remove(number);
    _installedNumbers.remove(number);
    _readers.remove(number);
    _changes.add(null);
  }

  void _remember(int number, PackReader reader) {
    _readers.remove(number);
    _readers[number] = reader;
    while (_readers.length > readerCache) {
      _readers.remove(_readers.keys.first);
    }
  }

  int get _packSize => manifest?.packSize ?? productionPackSize;

  @override
  int get installedThrough {
    final known = manifest;
    if (known == null) return 0;
    final have = installedNumbers;
    var number = 0;
    while (have.contains(number + 1) &&
        known.entryNumbered(number + 1) != null) {
      number++;
    }
    return number == 0 ? 0 : known.entryNumbered(number)!.lastLevel;
  }

  /// The number of the first pack after the unbroken installed run.
  int get nextMissingPack {
    final have = installedNumbers;
    var number = 1;
    while (have.contains(number)) {
      number++;
    }
    return number;
  }

  @override
  LevelAvailability availability(int level) {
    final known = manifest;
    if (level < 1 || level > campaignLevels || known == null) {
      return LevelAvailability.notPublished;
    }
    final number = packNumberFor(level, _packSize);
    if (installedNumbers.contains(number)) {
      final entry = known.entryNumbered(number);
      if (entry != null && entry.contains(level)) {
        return LevelAvailability.available;
      }
    }
    final entry = known.entryNumbered(number);
    return entry != null && entry.contains(level)
        ? LevelAvailability.needsDownload
        : LevelAvailability.notPublished;
  }

  Future<PackReader> _reader(int number) async {
    final cached = _readers.remove(number);
    if (cached != null) {
      _readers[number] = cached;
      return cached;
    }
    final known = manifest!;
    final entry = known.entryNumbered(number)!;
    final bundled = _bundledNumbers.contains(number);
    final bytes = bundled
        ? await assets('$assetFolder/${entry.file}')
        : await store.read(number);
    if (bytes == null) {
      _installedNumbers.remove(number);
      throw LevelUnavailable(
        entry.firstLevel,
        LevelAvailability.needsDownload,
        'pack file is missing',
      );
    }
    try {
      final reader = verifyPack(entry, bytes, manifest: known);
      _remember(number, reader);
      return reader;
    } on CatalogueFormatException catch (error) {
      if (!bundled) {
        // A damaged downloaded pack is removed so it is fetched again.
        await store.remove(number);
        _installedNumbers.remove(number);
        _changes.add(null);
      }
      throw LevelUnavailable(
        entry.firstLevel,
        LevelAvailability.needsDownload,
        error.message,
      );
    }
  }

  @override
  Future<VerifiedPuzzle> load(int level) async {
    final state = availability(level);
    if (state != LevelAvailability.available) {
      throw LevelUnavailable(level, state);
    }
    final reader = await _reader(packNumberFor(level, _packSize));
    try {
      return reader.levelAt(level).board;
    } on CatalogueFormatException catch (error) {
      throw LevelUnavailable(
        level,
        LevelAvailability.needsDownload,
        error.message,
      );
    }
  }

  void dispose() => _changes.close();
}
