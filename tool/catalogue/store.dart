import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'check.dart';
import 'identity.dart';

/// Which levels a run covers: ranges and single levels, in ascending order.
final class LevelSet {
  LevelSet(Iterable<int> levels) : levels = (levels.toSet().toList()..sort());

  factory LevelSet.parse(String text) {
    final levels = <int>[];
    for (final part in text.split(',')) {
      final trimmed = part.trim().replaceAll('_', '');
      if (trimmed.isEmpty) continue;
      final dash = trimmed.indexOf('-', 1);
      if (dash == -1) {
        levels.add(int.parse(trimmed));
      } else {
        final first = int.parse(trimmed.substring(0, dash));
        final last = int.parse(trimmed.substring(dash + 1));
        if (last < first) throw FormatException('Bad range "$trimmed"');
        for (var level = first; level <= last; level++) {
          levels.add(level);
        }
      }
    }
    if (levels.isEmpty) throw const FormatException('No levels given');
    if (levels.any((level) => level < 1)) {
      throw const FormatException('Levels start at 1');
    }
    return LevelSet(levels);
  }

  final List<int> levels;
  int get length => levels.length;

  /// The set as compact ranges, for the manifest.
  String describe() {
    final parts = <String>[];
    var start = levels.first;
    var previous = start;
    for (final level in levels.skip(1)) {
      if (level == previous + 1) {
        previous = level;
        continue;
      }
      parts.add(start == previous ? '$start' : '$start-$previous');
      start = level;
      previous = level;
    }
    parts.add(start == previous ? '$start' : '$start-$previous');
    return parts.join(',');
  }
}

/// Everything that decides whether two sets of results may be combined.
final class RunManifest {
  RunManifest({
    required this.identity,
    required this.levels,
    required this.chunk,
    required this.verifyEvery,
    required this.play,
    required this.created,
  });

  final EngineIdentity identity;
  final String levels;
  final int chunk;
  final int verifyEvery;
  final bool play;
  final String created;

  Map<String, Object?> toJson() => {
    'storageFormat': storageFormat,
    'engine': identity.toJson(),
    'engineId': identity.id,
    'levels': levels,
    'chunk': chunk,
    'verifyEvery': verifyEvery,
    'play': play,
    'created': created,
  };

  /// Why [other] cannot continue this run, or null when it can.
  String? incompatibility(RunManifest other) {
    if (other.identity.id != identity.id) {
      return 'the engine changed (${identity.id} -> ${other.identity.id})';
    }
    if (other.levels != levels) return 'the level set differs';
    if (other.chunk != chunk) return 'the chunk size differs';
    if (other.verifyEvery != verifyEvery)
      return 'the verification rate differs';
    if (other.play != play) return 'the play-through setting differs';
    return null;
  }

  static RunManifest fromJson(Map<String, dynamic> json) {
    final engine = json['engine'] as Map<String, dynamic>;
    return RunManifest(
      identity: EngineIdentity(
        commit: engine['commit'] as String,
        sourceHash: engine['sourceHash'] as String,
        dirty: engine['dirty'] as bool,
      ),
      levels: json['levels'] as String,
      chunk: json['chunk'] as int,
      verifyEvery: json['verifyEvery'] as int,
      play: json['play'] as bool,
      created: json['created'] as String,
    );
  }
}

/// One line of the results file.
final class LevelRecord {
  const LevelRecord({
    required this.level,
    required this.ms,
    required this.worker,
    required this.failures,
    required this.fallback,
    required this.variant,
    required this.requestedBand,
    required this.requestedArchetype,
    required this.requestedSize,
    required this.requestedMechanics,
    required this.actualBand,
    required this.actualArchetype,
    required this.actualSize,
    required this.actualMechanics,
    required this.difficulty,
    required this.tier,
    required this.clues,
    required this.attempts,
    required this.nodes,
    required this.deduce,
    required this.canonical,
    required this.raw,
    required this.digest,
    required this.bandExact,
    required this.style,
  });

  factory LevelRecord.of(LevelResult r) => LevelRecord(
    level: r.level,
    ms: r.milliseconds,
    worker: r.worker,
    failures: r.failures,
    fallback: r.fallback,
    variant: r.variant,
    requestedBand: r.requested.band,
    requestedArchetype: r.requested.archetype,
    requestedSize: r.requested.size,
    requestedMechanics: r.requested.mechanics,
    actualBand: r.actual.band,
    actualArchetype: r.actual.archetype,
    actualSize: r.actual.size,
    actualMechanics: r.actual.mechanics,
    difficulty: r.difficulty,
    tier: r.hardestTier,
    clues: r.clues,
    attempts: r.attempts,
    nodes: r.solverNodes,
    deduce: r.deduceCalls,
    canonical: r.canonical,
    raw: r.raw,
    digest: r.digest,
    bandExact: r.bandExact,
    style: r.style,
  );

  final int level, ms, worker, fallback, variant;
  final int requestedBand,
      requestedArchetype,
      requestedSize,
      requestedMechanics;
  final int actualBand, actualArchetype, actualSize, actualMechanics;
  final int tier, clues, attempts, nodes, deduce, canonical, raw, digest, style;
  final double difficulty;
  final bool bandExact;
  final List<String> failures;

  bool get passed => failures.isEmpty;

  String toLine() => [
    level,
    ms,
    worker,
    failures.isEmpty ? '-' : failures.join(','),
    fallback,
    variant,
    requestedBand,
    requestedArchetype,
    requestedSize,
    requestedMechanics,
    actualBand,
    actualArchetype,
    actualSize,
    actualMechanics,
    difficulty.toStringAsFixed(2),
    tier,
    clues,
    attempts,
    nodes,
    deduce,
    hex64(canonical),
    hex64(raw),
    hex64(digest),
    bandExact ? 1 : 0,
    style,
  ].join('\t');

  static LevelRecord parse(String line) {
    final f = line.split('\t');
    int i(int index) => int.parse(f[index]);
    int h(int index) => BigInt.parse(f[index], radix: 16).toSigned(64).toInt();
    return LevelRecord(
      level: i(0),
      ms: i(1),
      worker: i(2),
      failures: f[3] == '-' ? const [] : f[3].split(','),
      fallback: i(4),
      variant: i(5),
      requestedBand: i(6),
      requestedArchetype: i(7),
      requestedSize: i(8),
      requestedMechanics: i(9),
      actualBand: i(10),
      actualArchetype: i(11),
      actualSize: i(12),
      actualMechanics: i(13),
      difficulty: double.parse(f[14]),
      tier: i(15),
      clues: i(16),
      attempts: i(17),
      nodes: i(18),
      deduce: i(19),
      canonical: h(20),
      raw: h(21),
      digest: h(22),
      bandExact: f[23] == '1',
      style: i(24),
    );
  }
}

/// A repeated board found while validating.
final class DuplicatePair {
  const DuplicatePair(this.earlier, this.later, this.exact);
  final int earlier;
  final int later;

  /// True when both levels draw the identical board; false when one is a
  /// rotation or reflection of the other.
  final bool exact;
}

/// Files of one validation run, all under one directory:
///
/// - `manifest.json`: engine identity and configuration;
/// - `levels.tsv`: one line per level, each chunk closed by a `#chunk` line;
/// - `fingerprints.bin`: level, canonical hash, drawn hash, 20 bytes a level;
/// - `failures.jsonl`: diagnostics of every failing level;
/// - `STOP`: a request to stop after the chunks in flight.
///
/// A chunk counts as done only when its closing line was written, so a crash
/// loses at most the chunks that were in flight.
final class RunStore {
  RunStore(this.directory)
    : _levels = File('${directory.path}/levels.tsv'),
      _fingerprints = File('${directory.path}/fingerprints.bin'),
      _failures = File('${directory.path}/failures.jsonl'),
      manifestFile = File('${directory.path}/manifest.json');

  final Directory directory;
  final File manifestFile;
  final File _levels;
  final File _fingerprints;
  final File _failures;
  IOSink? _levelSink;
  IOSink? _fingerprintSink;
  IOSink? _failureSink;

  File get stopFile => File('${directory.path}/STOP');

  bool get exists => manifestFile.existsSync();

  RunManifest? readManifest() => exists
      ? RunManifest.fromJson(
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>,
        )
      : null;

  void create(RunManifest manifest) {
    directory.createSync(recursive: true);
    manifestFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
    );
  }

  void clear() {
    if (directory.existsSync()) {
      for (final entity in directory.listSync()) {
        if (entity is File) entity.deleteSync();
      }
    }
  }

  /// Completed chunks (by first level) and their records. A torn last chunk
  /// is dropped, and the file is cut back to the last complete one.
  ({Set<int> done, List<LevelRecord> records}) load() {
    final done = <int>{};
    final records = <LevelRecord>[];
    if (!_levels.existsSync()) return (done: done, records: records);
    final pending = <LevelRecord>[];
    var keep = 0;
    var offset = 0;
    for (final line in _levels.readAsLinesSync()) {
      offset += utf8.encode(line).length + 1;
      if (line.startsWith('#chunk ')) {
        done.add(int.parse(line.substring(7)));
        records.addAll(pending);
        pending.clear();
        keep = offset;
      } else if (line.isNotEmpty) {
        pending.add(LevelRecord.parse(line));
      }
    }
    if (keep < _levels.lengthSync()) {
      final bytes = _levels.readAsBytesSync();
      _levels.writeAsBytesSync(bytes.sublist(0, keep));
    }
    return (done: done, records: records);
  }

  /// Fingerprints of levels in completed chunks.
  Map<int, ({int canonical, int raw})> loadFingerprints(Set<int> levels) {
    final map = <int, ({int canonical, int raw})>{};
    if (!_fingerprints.existsSync()) return map;
    final bytes = _fingerprints.readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    for (var at = 0; at + 20 <= bytes.length; at += 20) {
      final level = data.getInt32(at);
      if (levels.contains(level)) {
        map[level] = (
          canonical: data.getInt64(at + 4),
          raw: data.getInt64(at + 12),
        );
      }
    }
    return map;
  }

  void open() {
    _levelSink = _levels.openWrite(mode: FileMode.append);
    _fingerprintSink = _fingerprints.openWrite(mode: FileMode.append);
    _failureSink = _failures.openWrite(mode: FileMode.append);
  }

  Future<void> appendChunk(int start, List<LevelResult> results) async {
    final lines = StringBuffer();
    final bytes = ByteData(20 * results.length);
    for (final (index, result) in results.indexed) {
      lines.writeln(LevelRecord.of(result).toLine());
      bytes
        ..setInt32(index * 20, result.level)
        ..setInt64(index * 20 + 4, result.canonical)
        ..setInt64(index * 20 + 12, result.raw);
    }
    lines.writeln('#chunk $start');
    _fingerprintSink!.add(bytes.buffer.asUint8List());
    _levelSink!.write(lines);
    await _fingerprintSink!.flush();
    await _levelSink!.flush();
  }

  void appendFailure(Map<String, Object?> detail) =>
      _failureSink!.writeln(jsonEncode(detail));

  Future<void> close() async {
    await _levelSink?.close();
    await _fingerprintSink?.close();
    await _failureSink?.flush();
    await _failureSink?.close();
  }

  List<Map<String, dynamic>> readFailures() => _failures.existsSync()
      ? [
          for (final line in _failures.readAsLinesSync())
            if (line.isNotEmpty) jsonDecode(line) as Map<String, dynamic>,
        ]
      : [];
}
