import 'dart:io';

import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/manifest.dart';

import '../catalogue/identity.dart';
import '../catalogue/production/export.dart';
import '../catalogue/production/keys.dart';
import '../catalogue/production/pool.dart';
import '../catalogue/production/produce.dart';
import '../catalogue/production/verify.dart';
import '../catalogue/production/workspace.dart';
import 'search_cache.dart';

Future<void> main(List<String> args) async {
  final dir = ProductionDir(Directory('run'));
  final config = dir.readConfig()!;
  final out = Directory('unsigned');
  final previous = verifyManifest(
    File('unsigned/manifest.json').readAsBytesSync(),
    File('previous.sig').readAsBytesSync(),
    CatalogueConfig.parse(File('/src/config.json').readAsStringSync()).keys,
  ).manifest;
  final identity = engineIdentity();
  final first = int.parse(args[0]);
  final count = int.parse(args[1]);
  if (!config.production ||
      !config.strictBand ||
      !previous.isProduction ||
      config.packSize != 10000 ||
      previous.totalLevels != (first - 1) * 10000 ||
      count < 1 ||
      count > 10) {
    throw StateError('Expected strict production inputs and consecutive packs');
  }
  final slot = config.slotFor(identity);
  final state = ProductionState.open(dir);
  final fallback = await IsolateRunner.start(4);
  try {
    if (state.highest != previous.totalLevels ||
        state.accepted != state.highest) {
      throw StateError('Ledger does not match the signed range');
    }
    config.target = '1-${(first + count - 1) * 10000}';
    dir.writeConfig(config);
    for (var n = first; n < first + count; n++) {
      final levels = List.generate(10000, (i) => (n - 1) * 10000 + i + 1);
      final runner = SearchCache(
        fallback,
        File('pack-$n.jsonl'),
        identity.id,
        levels,
      );
      final result = await produce(
        dir: dir,
        state: state,
        engineSlot: slot,
        runner: runner,
        levels: levels,
        budget: 4096,
      );
      if (result.progress.accepted != 10000 ||
          result.unresolvedLevels.isNotEmpty) {
        throw StateError('Incomplete pack $n: ${result.unresolvedLevels}');
      }
      stdout.writeln(
        'Pack $n: ${result.progress.accepted} accepted; ${result.progress.rejections}',
      );
    }
    final version = previous.catalogueVersion + 1;
    final export = exportPacks(
      dir: dir,
      state: state,
      config: config,
      out: out,
      target: PublishTarget(tag: 'catalogue-v$version'),
      catalogueVersion: version,
    );
    if (export.newPacks.length != count ||
        export.reusedPacks.length != first - 1) {
      throw StateError('Unexpected pack count');
    }
    writeExportReport(out, export);
  } finally {
    state.close();
    await fallback.close();
  }
  // Check the full client read path without ever uploading production keys.
  final temp = Directory.systemTemp.createTempSync('check');
  try {
    final key = generateSigningKey(temp, 'modal-check');
    final signature = signManifestFile(
      out,
      File('${temp.path}/signing.key'),
      key.id,
    );
    final report = verifyCatalogue(out, keys: [key], requireProduction: true);
    signature.deleteSync();
    if (!report.ok || report.levels != (first + count - 1) * 10000) {
      throw StateError('Verification failed: ${report.errors.take(10)}');
    }
    stdout.writeln(
      'Verified ${report.levels} levels in ${report.packs} packs.',
    );
  } finally {
    temp.deleteSync(recursive: true);
  }
}
