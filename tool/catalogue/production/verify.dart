import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/engine/difficulty.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/puzzle_solver.dart';

import 'index.dart';

/// The outcome of verifying a directory of packs.
final class VerifyReport {
  final List<String> errors = [];
  int packs = 0;
  int levels = 0;
  int bytes = 0;
  int recertified = 0;
  String? keyId;
  Manifest? manifest;

  bool get ok => errors.isEmpty;
}

/// Verifies an exported catalogue the way a phone and a reviewer would.
///
/// Checks the manifest signature against [keys]; each pack's size, SHA-256,
/// header, block checksums and agreement with the manifest; that every level
/// decodes and replays through the game's rules; that no board repeats another
/// anywhere in the catalogue, under rotation or reflection, with hash matches
/// confirmed against the boards themselves; and that levels are contiguous.
/// With [recertifyEvery] above zero it also re-proves uniqueness and logic
/// solvability for every n-th level.
VerifyReport verifyCatalogue(
  Directory dir, {
  required List<TrustedKey> keys,
  bool requireProduction = false,
  int recertifyEvery = 0,
  void Function(String line)? log,
}) {
  final report = VerifyReport();
  final manifestFile = File('${dir.path}/manifest.json');
  final signatureFile = File('${dir.path}/manifest.sig');
  if (!manifestFile.existsSync() || !signatureFile.existsSync()) {
    report.errors.add('manifest.json and manifest.sig are both required');
    return report;
  }
  final SignedManifest signed;
  try {
    signed = verifyManifest(
      manifestFile.readAsBytesSync(),
      signatureFile.readAsBytesSync(),
      keys,
    );
  } on CatalogueFormatException catch (error) {
    report.errors.add(error.message);
    return report;
  }
  final manifest = signed.manifest;
  report.manifest = manifest;
  report.keyId = signed.keyId;
  if (requireProduction && !manifest.isProduction) {
    report.errors.add('The manifest is a development catalogue');
  }

  final index = FingerprintIndex(capacity: manifest.totalLevels * 2);
  final readers = <int, PackReader>{};
  final levelOf = <int, int>{}; // pack number -> first level, for lookups
  var expectedLevel = 1;
  for (final entry in manifest.packs) {
    log?.call('pack ${entry.number}/${manifest.packs.length}');
    final file = File('${dir.path}/${entry.file}');
    if (!file.existsSync()) {
      report.errors.add('${entry.file} is missing');
      continue;
    }
    final bytes = file.readAsBytesSync();
    final PackReader reader;
    try {
      reader = verifyPack(entry, bytes, manifest: manifest);
    } on CatalogueFormatException catch (error) {
      report.errors.add('${entry.file}: ${error.message}');
      continue;
    }
    if (reader.header.catalogueVersion != entry.since) {
      report.errors.add('${entry.file}: header version differs from manifest');
    }
    if (entry.firstLevel != expectedLevel) {
      report.errors.add('${entry.file}: levels are not contiguous');
    }
    expectedLevel = entry.lastLevel + 1;
    readers[entry.number] = reader;
    levelOf[entry.number] = entry.firstLevel;
    report.packs++;
    report.bytes += bytes.length;

    for (var level = entry.firstLevel; level <= entry.lastLevel; level++) {
      final DecodedLevel decoded;
      try {
        decoded = reader.levelAt(level);
      } on CatalogueFormatException catch (error) {
        report.errors.add('level $level: ${error.message}');
        continue;
      }
      report.levels++;
      final puzzle = decoded.board.puzzle;
      final text = canonicalBoard(puzzle);
      final hash = hashText(text);
      for (final other in index.lookup(hash)) {
        final otherEntry = manifest.entryForLevel(other)!;
        final earlier = readers[otherEntry.number]!.levelAt(other).board.puzzle;
        if (canonicalBoard(earlier) == text) {
          report.errors.add(
            'level $level repeats level $other '
            '(${rawBoard(earlier) == rawBoard(puzzle) ? 'exactly' : 'rotated or reflected'})',
          );
        }
      }
      index.add(hash, level);
      if (recertifyEvery > 0 && level % recertifyEvery == 0) {
        report.recertified++;
        final proof = solve(puzzle, budget: 8000000);
        if (!proof.unique ||
            proof.first!.join(',') != decoded.board.solution.join(',')) {
          report.errors.add('level $level is not uniquely solvable');
        }
        final logic = deduce(puzzle);
        if (!logic.solved ||
            logic.path!.join(',') != decoded.board.solution.join(',')) {
          report.errors.add('level $level is not solvable by logic');
        }
        final profile = decoded.board.profile!;
        if (logic.hardestTier > tierCap(profile.band)) {
          report.errors.add('level $level needs a harder tier than its band');
        }
      }
    }
  }
  return report;
}

/// Encoded sizes of the packs in [dir], with a projection to a full catalogue.
String sizeReport(Directory dir) {
  final manifestFile = File('${dir.path}/manifest.json');
  final manifest = Manifest.parse(manifestFile.readAsBytesSync());
  final out = StringBuffer();
  var totalLevels = 0;
  var totalBytes = 0;
  var totalRecords = 0;
  var rawBlocks = 0;
  final bySize = <int, List<int>>{};
  final byBand = <String, List<int>>{};
  final recordSizes = <int>[];
  for (final entry in manifest.packs) {
    final bytes = File('${dir.path}/${entry.file}').readAsBytesSync();
    final reader = PackReader.parse(bytes);
    var records = 0;
    for (var level = entry.firstLevel; level <= entry.lastLevel; level++) {
      final record = reader.recordFor(level);
      records += record.length;
      recordSizes.add(record.length);
      final decoded = decodeLevel(record);
      bySize
          .putIfAbsent(decoded.board.puzzle.size, () => [])
          .add(record.length);
      byBand
          .putIfAbsent(decoded.board.profile!.band.name, () => [])
          .add(record.length);
    }
    final headerAndIndex = reader.header.dataOffset;
    rawBlocks += records;
    totalRecords += entry.count;
    totalLevels += entry.count;
    totalBytes += bytes.length;
    out.writeln(
      '${entry.file}: ${entry.count} levels, ${bytes.length} bytes '
      '(${(bytes.length / entry.count).toStringAsFixed(1)} B/level; '
      'records alone ${(records / entry.count).toStringAsFixed(1)} B/level; '
      'header and index $headerAndIndex B)',
    );
  }
  if (totalLevels == 0) return 'No levels.\n';
  recordSizes.sort();
  final perLevel = totalBytes / totalLevels;
  out
    ..writeln('Total: $totalLevels levels, $totalBytes bytes on disk')
    ..writeln(
      'Mean ${perLevel.toStringAsFixed(2)} B/level after compression; '
      'raw records ${(rawBlocks / totalRecords).toStringAsFixed(2)} B/level '
      '(smallest ${recordSizes.first}, median '
      '${recordSizes[recordSizes.length ~/ 2]}, largest ${recordSizes.last})',
    )
    ..writeln(
      'Compression saves '
      '${((1 - totalBytes / rawBlocks) * 100).toStringAsFixed(1)}% of the raw '
      'record bytes, header and index included.',
    )
    ..writeln(
      'Projected: ${_mb(perLevel * 10000)} MB for a 10,000-level pack, '
      '${_mb(perLevel * 1000000)} MB for 1,000,000 levels.',
    );
  String line(String label, List<int> sizes) =>
      '  $label: ${sizes.length} levels, mean '
      '${(sizes.reduce((a, b) => a + b) / sizes.length).toStringAsFixed(1)} B, '
      'max ${sizes.reduce(math.max)} B';
  out.writeln('Raw record size by board size:');
  for (final size in bySize.keys.toList()..sort()) {
    out.writeln(line('${size}x$size', bySize[size]!));
  }
  out.writeln('Raw record size by band:');
  for (final band in byBand.keys.toList()..sort()) {
    out.writeln(line(band, byBand[band]!));
  }
  return out.toString();
}

String _mb(double bytes) => (bytes / 1e6).toStringAsFixed(2);

/// Reads a pack file for tests and tools.
Uint8List readPackFile(Directory dir, int number) =>
    File('${dir.path}/${packFileName(number)}').readAsBytesSync();
