import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/puzzle.dart';

import '../identity.dart' show EngineIdentity;
import 'index.dart';
import 'ledger.dart';

/// One engine that produced boards in a production directory.
final class EngineRecord {
  const EngineRecord({
    required this.slot,
    required this.id,
    required this.commit,
    required this.dirty,
  });

  final int slot;

  /// `generationVersion-sourceHash`, as in [EngineIdentity.id].
  final String id;
  final String commit;
  final bool dirty;

  /// The 64-bit identity written into pack headers.
  int get hash => hashText(id);

  Map<String, Object?> toJson() => {
    'slot': slot,
    'id': id,
    'commit': commit,
    'dirty': dirty,
  };

  factory EngineRecord.fromJson(Map<String, Object?> json) => EngineRecord(
    slot: json['slot']! as int,
    id: json['id']! as String,
    commit: json['commit']! as String,
    dirty: json['dirty']! as bool,
  );
}

/// What a production directory was started with. It is written once and only
/// ever extended: levels already accepted are never judged by new settings.
final class ProductionConfig {
  ProductionConfig({
    required this.packSize,
    required this.channel,
    required this.strictBand,
    required this.engines,
    this.target,
  });

  final int packSize;

  /// The level range of the latest `produce`, so `resume` needs no flags.
  String? target;

  /// `production` or `development`.
  final String channel;

  /// Whether a candidate's measured band must equal the level's band.
  final bool strictBand;
  final List<EngineRecord> engines;

  bool get production => channel == 'production';

  Map<String, Object?> toJson() => {
    'format': 1,
    'packSize': packSize,
    'channel': channel,
    'strictBand': strictBand,
    'target': target,
    'engines': [for (final e in engines) e.toJson()],
  };

  factory ProductionConfig.fromJson(Map<String, Object?> json) =>
      ProductionConfig(
        packSize: json['packSize']! as int,
        channel: json['channel']! as String,
        strictBand: json['strictBand']! as bool,
        target: json['target'] as String?,
        engines: [
          for (final e in json['engines']! as List)
            EngineRecord.fromJson(e! as Map<String, Object?>),
        ],
      );

  /// The slot of [identity], adding it when it is new.
  int slotFor(EngineIdentity identity) {
    for (final engine in engines) {
      if (engine.id == identity.id) return engine.slot;
    }
    engines.add(
      EngineRecord(
        slot: engines.length,
        id: identity.id,
        commit: identity.commit,
        dirty: identity.dirty,
      ),
    );
    return engines.length - 1;
  }
}

/// The files of one production directory.
final class ProductionDir {
  ProductionDir(this.root);

  final Directory root;

  File get accepted => File('${root.path}/accepted.bin');
  File get unresolved => File('${root.path}/unresolved.jsonl');
  File get config => File('${root.path}/production.json');
  File get stats => File('${root.path}/stats.json');
  File get status => File('${root.path}/status.json');
  File get stop => File('${root.path}/STOP');

  bool get exists => config.existsSync();

  ProductionConfig? readConfig() {
    if (!config.existsSync()) return null;
    return ProductionConfig.fromJson(
      jsonDecode(config.readAsStringSync()) as Map<String, Object?>,
    );
  }

  void writeConfig(ProductionConfig value) {
    root.createSync(recursive: true);
    final text = const JsonEncoder.withIndent('  ').convert(value.toJson());
    final staging = File('${config.path}.tmp')..writeAsStringSync('$text\n');
    staging.renameSync(config.path);
  }
}

/// The accepted levels of a production directory, held as hashes and file
/// offsets so a million levels do not need a million boards in memory.
final class ProductionState {
  ProductionState._(
    this.dir,
    this.log,
    this.index,
    this.offsets,
    this.accepted,
    this.highest,
  );

  final ProductionDir dir;
  final AcceptedLog log;
  final FingerprintIndex index;
  final OffsetTable offsets;
  int accepted;
  int highest;
  RandomAccessFile? _reader;
  final Map<int, Puzzle> _boards = {};

  /// Scans `accepted.bin`, dropping a torn last entry. Only hashes and
  /// offsets are kept; the records stay on disk.
  static ProductionState open(ProductionDir dir) {
    final index = FingerprintIndex(capacity: 1 << 12);
    final offsets = OffsetTable();
    var accepted = 0;
    var highest = 0;
    final log = AcceptedLog.open(
      dir.accepted,
      onEntry: (entry, offset) {
        if (offsets.has(entry.level)) {
          throw CatalogueFormatException(
            'Level ${entry.level} is logged twice',
          );
        }
        offsets.set(entry.level, offset);
        index.add(entry.canonical, entry.level);
        accepted++;
        if (entry.level > highest) highest = entry.level;
      },
    );
    return ProductionState._(dir, log, index, offsets, accepted, highest);
  }

  void _register(AcceptedEntry entry, int offset) {
    offsets.set(entry.level, offset);
    index.add(entry.canonical, entry.level);
    accepted++;
    if (entry.level > highest) highest = entry.level;
  }

  bool has(int level) => offsets.has(level);

  /// Appends [entry] to the log and the index.
  void add(AcceptedEntry entry, {Puzzle? board}) {
    if (has(entry.level)) {
      throw StateError('Level ${entry.level} is already accepted');
    }
    final offset = log.append(entry);
    _register(entry, offset);
    if (board != null) _remember(entry.level, board);
  }

  void _remember(int level, Puzzle puzzle) {
    _boards.remove(level);
    _boards[level] = puzzle;
    while (_boards.length > 24) {
      _boards.remove(_boards.keys.first);
    }
  }

  AcceptedEntry entryOf(int level) {
    final offset = offsets[level];
    if (offset < 0) throw RangeError.value(level, 'level', 'not accepted');
    log.flush();
    final reader = _reader ??= dir.accepted.openSync();
    return AcceptedLog.read(reader, offset);
  }

  /// The decoded board of an accepted level, cached for the last few.
  Puzzle boardOf(int level) {
    final cached = _boards.remove(level);
    if (cached != null) {
      _boards[level] = cached;
      return cached;
    }
    final puzzle = decodeLevel(entryOf(level).record).board.puzzle;
    _remember(level, puzzle);
    return puzzle;
  }

  /// Why a board with [canonical] hash and canonical text [text] may not be
  /// accepted as [level], or null. Hash matches are confirmed against the
  /// stored boards, so a hash collision between different boards is never
  /// mistaken for a duplicate.
  String? duplicateOf(int canonical, Puzzle puzzle, int level) {
    String? text;
    for (final other in index.lookup(canonical)) {
      if (other == level) continue;
      text ??= canonicalBoard(puzzle);
      final earlier = boardOf(other);
      if (canonicalBoard(earlier) != text) continue;
      return rawBoard(earlier) == rawBoard(puzzle)
          ? 'duplicate_exact'
          : 'duplicate_symmetric';
    }
    return null;
  }

  void close() {
    _reader?.closeSync();
    log.close();
  }
}
