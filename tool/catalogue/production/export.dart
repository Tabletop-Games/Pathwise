import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';

import 'ledger.dart';
import 'workspace.dart';

/// Where the new packs of an export are published from.
final class PublishTarget {
  const PublishTarget({
    required this.packagePrefix,
    required this.packsPerPackage,
    required this.version,
    required this.tag,
  });

  /// npm package name prefix, such as `pathwise-catalogue`. Packs 1..N go to
  /// `<prefix>-001`, the next [packsPerPackage] to `<prefix>-002`, and so on.
  final String packagePrefix;
  final int packsPerPackage;

  /// The npm version and GitHub release tag the new packs are published
  /// under. Packs published earlier keep theirs.
  final String version;
  final String tag;

  String packageFor(int packNumber) =>
      '$packagePrefix-${((packNumber - 1) ~/ packsPerPackage + 1).toString().padLeft(3, '0')}';
}

/// What an export wrote.
final class ExportResult {
  const ExportResult({
    required this.manifest,
    required this.newPacks,
    required this.reusedPacks,
    required this.skippedPacks,
  });

  final Manifest manifest;
  final List<int> newPacks;
  final List<int> reusedPacks;

  /// Packs that were not exported, with why.
  final Map<int, String> skippedPacks;
}

/// Writes every complete pack of [state] into [out], and a manifest listing
/// them. Existing packs are immutable: one that is already in [out] is kept
/// byte for byte, and an export that would change it fails.
///
/// Only an unbroken run of complete packs starting at pack 1 is exported, and
/// never a pack with an unresolved level in it. With [allowShort] the last
/// pack may hold fewer than [ProductionConfig.packSize] levels, which is for
/// development fixtures only.
ExportResult exportPacks({
  required ProductionDir dir,
  required ProductionState state,
  required ProductionConfig config,
  required Directory out,
  required PublishTarget target,
  required int catalogueVersion,
  bool allowShort = false,
}) {
  out.createSync(recursive: true);
  final manifestFile = File('${out.path}/manifest.json');
  final previous = manifestFile.existsSync()
      ? Manifest.parse(manifestFile.readAsBytesSync())
      : null;
  if (previous != null) {
    if (previous.packSize != config.packSize) {
      throw StateError('The existing manifest uses another pack size');
    }
    if (catalogueVersion <= previous.catalogueVersion) {
      throw StateError(
        'The catalogue version must rise: the existing manifest is '
        '${previous.catalogueVersion}',
      );
    }
  }
  final unresolved = {
    for (final entry in UnresolvedLog(dir.unresolved).read().values)
      if (!state.has(entry.level)) entry.level,
  };

  final entries = <PackEntry>[];
  final reused = <int>[];
  final fresh = <int>[];
  final skipped = <int, String>{};
  for (var number = 1; ; number++) {
    final first = firstLevelOfPack(number, config.packSize);
    var count = 0;
    while (count < config.packSize && state.has(first + count)) {
      count++;
    }
    if (count == 0) break;
    var last = first + config.packSize - 1;
    if (count < config.packSize) {
      final complete = allowShort && state.highest <= first + count - 1;
      if (!complete) {
        skipped[number] = unresolved.any((l) => l >= first && l <= last)
            ? 'has unresolved levels'
            : 'is incomplete ($count of ${config.packSize} levels)';
        break;
      }
      last = first + count - 1;
    }
    final old = previous?.entryNumbered(number);
    final pack = _build(
      state,
      config,
      number,
      first,
      last - first + 1,
      old?.since ?? catalogueVersion,
    );
    final file = File('${out.path}/${packFileName(number)}');
    final bytes = pack;
    final hash = sha256Hex(bytes);
    if (old != null) {
      if (old.sha256 != hash) {
        throw StateError(
          'Pack $number would change. Packs are immutable: it was published '
          'with ${old.sha256}, this export builds $hash.',
        );
      }
      if (!file.existsSync()) {
        file.writeAsBytesSync(bytes);
      } else if (sha256Hex(file.readAsBytesSync()) != hash) {
        throw StateError(
          '${file.path} was modified after it was published. Restore it; '
          'packs are immutable.',
        );
      }
      entries.add(old);
      reused.add(number);
    } else {
      if (file.existsSync() && sha256Hex(file.readAsBytesSync()) != hash) {
        throw StateError(
          '${file.path} exists and differs from what this export builds. '
          'Choose another --out or remove it deliberately.',
        );
      }
      file.writeAsBytesSync(bytes);
      entries.add(
        PackEntry(
          number: number,
          firstLevel: first,
          lastLevel: last,
          bytes: bytes.length,
          sha256: hash,
          since: catalogueVersion,
          package: target.packageFor(number),
          version: target.version,
          tag: target.tag,
        ),
      );
      fresh.add(number);
    }
    if (count < config.packSize) break;
  }
  if (entries.isEmpty) {
    throw StateError(
      'Nothing to export: pack 1 is not complete'
      '${skipped[1] == null ? '' : ' (${skipped[1]})'}.',
    );
  }
  if (fresh.isEmpty && previous != null) {
    throw StateError('Nothing new to export. Every complete pack is in $out.');
  }
  final manifest = Manifest(
    catalogueVersion: catalogueVersion,
    channel: config.channel,
    engine: _engineLabel(config),
    packSize: config.packSize,
    packs: entries,
  );
  manifestFile.writeAsBytesSync(manifest.toBytes());
  // A signature for an older manifest must not sit beside a new one.
  final signature = File('${out.path}/manifest.sig');
  if (signature.existsSync()) signature.deleteSync();
  return ExportResult(
    manifest: manifest,
    newPacks: fresh,
    reusedPacks: reused,
    skippedPacks: skipped,
  );
}

String _engineLabel(ProductionConfig config) =>
    config.engines.map((e) => e.id).join(',');

Uint8List _build(
  ProductionState state,
  ProductionConfig config,
  int number,
  int first,
  int count,
  int catalogueVersion,
) {
  int? engine;
  late PackBuilder builder;
  for (var i = 0; i < count; i++) {
    final entry = state.entryOf(first + i);
    if (engine == null) {
      engine = entry.engine;
      builder = PackBuilder(
        packNumber: number,
        firstLevel: first,
        catalogueVersion: catalogueVersion,
        engine: config.engines[engine].hash,
        development: !config.production,
      );
    } else if (entry.engine != engine) {
      throw StateError(
        'Pack $number mixes engines (levels from ${config.engines[engine].id} '
        'and ${config.engines[entry.engine].id}). Produce each pack with one '
        'engine.',
      );
    }
    builder.add(entry.record);
  }
  final bytes = builder.build();
  final reader = PackReader.parse(bytes);
  // Read every level back: the pack must decode to the boards that were
  // accepted, with the fingerprints in the log.
  for (var i = 0; i < count; i++) {
    final decoded = reader.levelAt(first + i);
    final entry = state.entryOf(first + i);
    if (hashText(canonicalBoard(decoded.board.puzzle)) != entry.canonical) {
      throw StateError('Level ${first + i} does not decode to its fingerprint');
    }
  }
  return bytes;
}

/// A sidecar written next to the manifest with the numbers a release needs.
void writeExportReport(Directory out, ExportResult result) {
  final report = {
    'catalogueVersion': result.manifest.catalogueVersion,
    'channel': result.manifest.channel,
    'totalLevels': result.manifest.totalLevels,
    'newPacks': result.newPacks,
    'reusedPacks': result.reusedPacks,
    'bytes': result.manifest.packs.fold<int>(0, (sum, p) => sum + p.bytes),
  };
  File('${out.path}/export.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(report)}\n',
  );
}
