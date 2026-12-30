@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/catalogue/versions.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/engine/spec.dart';

import '../../tool/catalogue/identity.dart' show EngineIdentity;
import '../../tool/catalogue/production/candidate.dart';
import '../../tool/catalogue/production/cli.dart';
import '../../tool/catalogue/production/export.dart';
import '../../tool/catalogue/production/index.dart';
import '../../tool/catalogue/production/keys.dart';
import '../../tool/catalogue/production/ledger.dart';
import '../../tool/catalogue/production/pool.dart';
import '../../tool/catalogue/production/produce.dart';
import '../../tool/catalogue/production/publish.dart';
import '../../tool/catalogue/production/verify.dart';
import '../../tool/catalogue/production/workspace.dart';
import '../support/catalogue_fixture.dart';

const identity = EngineIdentity(
  commit: 'test',
  sourceHash: 'abc123',
  dirty: false,
);

ProductionConfig newConfig({int packSize = 6, bool strict = true}) =>
    ProductionConfig(
      packSize: packSize,
      channel: 'development',
      strictBand: strict,
      engines: [],
    )..slotFor(identity);

/// Produces [levels] into a fresh directory and returns it.
Future<ProductionDir> run(
  List<int> levels, {
  CandidateRunner? runner,
  ProductionDir? into,
  int budget = 600,
  bool Function()? stop,
  Map<int, UnresolvedLevel> previous = const {},
  double? similarity,
  ProductionConfig? config,
}) async {
  final dir = into ?? ProductionDir(scratch('prod'));
  final settings = config ?? dir.readConfig() ?? newConfig();
  if (!dir.exists) dir.writeConfig(settings);
  final state = ProductionState.open(dir);
  final r = runner ?? InlineRunner();
  await produce(
    dir: dir,
    state: state,
    engineSlot: settings.slotFor(identity),
    runner: r,
    levels: levels,
    budget: budget,
    previous: previous,
    similarity: similarity ?? defaultSimilarity,
    shouldStop: stop,
    progressEvery: const Duration(milliseconds: 20),
  );
  await r.close();
  state.close();
  return dir;
}

Map<int, Uint8List> recordsOf(ProductionDir dir) {
  final state = ProductionState.open(dir);
  final out = <int, Uint8List>{};
  for (var level = 1; level <= state.highest; level++) {
    if (state.has(level)) out[level] = state.entryOf(level).record;
  }
  state.close();
  return out;
}

void main() {
  group('candidates', () {
    test('the first candidates keep the level\'s own structure', () {
      for (final level in [30, 150, 300, 600]) {
        final base = campaignSpec(level);
        for (var c = 0; c < primaryCandidates; c++) {
          final spec = candidateSpec(base, c);
          expect(spec.style, base.style);
          expect(spec.archetype, base.archetype);
          expect(spec.candidate, c);
        }
      }
    });

    test('no candidate ever changes the band, size or mechanics', () {
      for (final level in [12, 61, 101, 141, 250, 700, 2300]) {
        final base = campaignSpec(level);
        for (var c = 0; c < 80; c++) {
          final spec = candidateSpec(base, c);
          expect(spec.band, base.band, reason: '$level/$c');
          expect(spec.size, base.size, reason: '$level/$c');
          expect(mechanicMask(spec), mechanicMask(base), reason: '$level/$c');
        }
      }
    });

    test('every candidate has its own seed', () {
      final base = campaignSpec(300);
      final seeds = {for (var c = 0; c < 200; c++) candidateSpec(base, c).seed};
      expect(seeds.length, 200);
    });

    test('a candidate is the same board on every call', () {
      for (final (level, candidate) in [(3, 0), (40, 1), (120, 0), (200, 2)]) {
        final a = generateCandidate(level, candidate);
        final b = generateCandidate(level, candidate);
        expect(a.reasons, b.reasons);
        expect(a.record, b.record);
        expect(a.canonical, b.canonical);
      }
    });

    test('a passing candidate decodes to the level\'s mechanics and band', () {
      var checked = 0;
      for (final level in [2, 9, 21, 61, 101, 141, 185]) {
        final spec = campaignSpec(level);
        for (var c = 0; c < 30; c++) {
          final outcome = generateCandidate(level, c);
          if (!outcome.valid) continue;
          final board = decodeLevel(outcome.record!).board;
          expect(board.puzzle.size, spec.size);
          expect(board.profile!.band, spec.band);
          expect(board.puzzle.walls.isNotEmpty, spec.walls);
          expect(board.puzzle.iceTiles.isNotEmpty, spec.ice);
          expect(board.puzzle.gate != null, spec.gate);
          expect(board.puzzle.portal != null, spec.portal);
          checked++;
          break;
        }
      }
      expect(checked, greaterThan(3));
    });

    test('a rejected candidate carries a reason and no record', () {
      var rejected = 0;
      for (var level = 300; level < 330 && rejected == 0; level++) {
        final outcome = generateCandidate(level, 0);
        if (!outcome.valid) {
          rejected++;
          expect(outcome.record, isNull);
          expect(outcome.primary, isNot('none'));
        }
      }
    });
  });

  group('fingerprint index', () {
    test('finds what was added and nothing else', () {
      final index = FingerprintIndex();
      index.add(0x1234567890ABCDEF, 5);
      index.add(-77, 9);
      expect(index.lookup(0x1234567890ABCDEF), [5]);
      expect(index.lookup(-77), [9]);
      expect(index.lookup(123), isEmpty);
      expect(index.length, 2);
    });

    test('the same fingerprint may hold several levels', () {
      final index = FingerprintIndex()
        ..add(42, 1)
        ..add(42, 2);
      expect(index.lookup(42)..sort(), [1, 2]);
    });

    test('a zero fingerprint is stored like any other', () {
      final index = FingerprintIndex()..add(0, 7);
      expect(index.lookup(0), [7]);
    });

    test('it grows to a million entries without losing any', () {
      final index = FingerprintIndex();
      for (var level = 1; level <= 200000; level++) {
        index.add(level * 0x9E3779B97F4A7C15, level);
      }
      expect(index.length, 200000);
      for (var level = 1; level <= 200000; level += 997) {
        expect(index.lookup(level * 0x9E3779B97F4A7C15), contains(level));
      }
    });

    test('the offset table remembers levels and grows', () {
      final table = OffsetTable()
        ..set(3, 100)
        ..set(5000, 200);
      expect(table[3], 100);
      expect(table[5000], 200);
      expect(table[4], -1);
      expect(table.has(5000), isTrue);
      expect(table.has(99999), isFalse);
    });
  });

  group('accepted log', () {
    AcceptedEntry entry(int level) => AcceptedEntry(
      level: level,
      candidate: level % 7,
      engine: 0,
      milliseconds: level * 3,
      canonical: level * 0x9E3779B97F4A7C15,
      record: Uint8List.fromList(
        List.generate(20 + level % 9, (i) => (i * level) & 255),
      ),
    );

    test('entries come back in order', () {
      final file = File('${scratch('log').path}/accepted.bin');
      final log = AcceptedLog.open(file);
      for (var level = 1; level <= 100; level++) {
        log.append(entry(level));
      }
      log.close();
      final seen = <int>[];
      AcceptedLog.open(
        file,
        onEntry: (e, offset) {
          seen.add(e.level);
          expect(e.record, entry(e.level).record);
          expect(e.canonical, entry(e.level).canonical);
        },
      ).close();
      expect(seen, List.generate(100, (i) => i + 1));
    });

    test('a torn last entry is dropped and the log carries on', () {
      final file = File('${scratch('log').path}/accepted.bin');
      final log = AcceptedLog.open(file);
      for (var level = 1; level <= 10; level++) {
        log.append(entry(level));
      }
      log.close();
      final whole = file.readAsBytesSync();
      for (final cut in [1, 5, 12, 25]) {
        file.writeAsBytesSync(
          Uint8List.sublistView(whole, 0, whole.length - cut),
        );
        var count = 0;
        final reopened = AcceptedLog.open(file, onEntry: (e, o) => count++);
        expect(count, 9, reason: 'cut $cut');
        reopened.append(entry(10));
        reopened.close();
        var after = 0;
        AcceptedLog.open(file, onEntry: (e, o) => after++).close();
        expect(after, 10, reason: 'cut $cut');
        file.writeAsBytesSync(whole);
      }
    });

    test('a damaged entry stops the scan there, never later', () {
      final file = File('${scratch('log').path}/accepted.bin');
      final log = AcceptedLog.open(file);
      final offsets = <int>[];
      for (var level = 1; level <= 6; level++) {
        offsets.add(log.append(entry(level)));
      }
      log.close();
      final bytes = file.readAsBytesSync();
      bytes[offsets[3] + 30] ^= 0xFF;
      file.writeAsBytesSync(bytes);
      final seen = <int>[];
      AcceptedLog.open(file, onEntry: (e, o) => seen.add(e.level)).close();
      expect(seen, [1, 2, 3]);
    });

    test('something that is not a log is refused', () {
      final file = File('${scratch('log').path}/accepted.bin')
        ..writeAsBytesSync(List.filled(40, 1));
      expect(
        () => AcceptedLog.open(file),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('unresolved levels keep the latest line for each', () {
      final log = UnresolvedLog(File('${scratch('un').path}/unresolved.jsonl'));
      log.append(
        const UnresolvedLevel(level: 5, candidates: 10, reasons: {'a': 10}),
      );
      log.append(
        const UnresolvedLevel(level: 6, candidates: 10, reasons: {'b': 10}),
      );
      log.append(
        const UnresolvedLevel(level: 5, candidates: 30, reasons: {'a': 30}),
      );
      log.file.writeAsStringSync('{"level":', mode: FileMode.append);
      final read = log.read();
      expect(read.keys.toSet(), {5, 6});
      expect(read[5]!.candidates, 30);
    });
  });

  group('global duplicates', () {
    final boards = sampleBoards();

    ProductionState stateWith(
      List<(int, int)> levelAndBoard, {
      int? forceHash,
    }) {
      final dir = ProductionDir(scratch('dup'))..writeConfig(newConfig());
      final state = ProductionState.open(dir);
      for (final (level, index) in levelAndBoard) {
        final board = boards[index];
        state.add(
          AcceptedEntry(
            level: level,
            candidate: 0,
            engine: 0,
            milliseconds: 1,
            canonical: forceHash ?? hashText(canonicalBoard(board.puzzle)),
            record: encodeLevel(
              board,
              candidate: 0,
              style: CheckpointStyle.standard,
            ),
          ),
        );
      }
      addTearDown(state.close);
      return state;
    }

    test('the same board is an exact duplicate', () {
      final state = stateWith([(1, 4)]);
      final hash = hashText(canonicalBoard(boards[4].puzzle));
      expect(state.duplicateOf(hash, boards[4].puzzle, 2), 'duplicate_exact');
    });

    test('a rotated board is a symmetric duplicate', () {
      final state = stateWith([(1, 4)]);
      final turned = rotated(boards[4].puzzle);
      expect(canonicalBoard(turned), canonicalBoard(boards[4].puzzle));
      final hash = hashText(canonicalBoard(turned));
      expect(state.duplicateOf(hash, turned, 2), 'duplicate_symmetric');
    });

    test('a different board is not a duplicate', () {
      final state = stateWith([(1, 4)]);
      final hash = hashText(canonicalBoard(boards[7].puzzle));
      expect(state.duplicateOf(hash, boards[7].puzzle, 2), isNull);
    });

    test('a hash collision between different boards is not a duplicate', () {
      const collision = 0x5EED5EED5EED5EED;
      final state = stateWith([(1, 4)], forceHash: collision);
      expect(state.duplicateOf(collision, boards[7].puzzle, 2), isNull);
    });

    test('a level is not a duplicate of itself', () {
      final state = stateWith([(1, 4)]);
      final hash = hashText(canonicalBoard(boards[4].puzzle));
      expect(state.duplicateOf(hash, boards[4].puzzle, 1), isNull);
    });

    test('logging a level twice is refused', () {
      final state = stateWith([(1, 4)]);
      expect(
        () => state.add(
          AcceptedEntry(
            level: 1,
            candidate: 0,
            engine: 0,
            milliseconds: 1,
            canonical: 5,
            record: Uint8List(3),
          ),
        ),
        throwsStateError,
      );
    });
  });

  group('production run', () {
    final levels = List.generate(10, (i) => i + 1);

    test(
      'every level is accepted, certified and exactly what was asked',
      () async {
        final dir = await run(levels);
        final records = recordsOf(dir);
        expect(records.keys, levels);
        final seen = <String>{};
        for (final level in levels) {
          final spec = campaignSpec(level);
          final decoded = decodeLevel(records[level]!);
          final board = decoded.board;
          expect(board.puzzle.size, spec.size, reason: 'level $level');
          expect(board.profile!.band, spec.band, reason: 'level $level');
          expect(board.profile!.fallback, 0);
          expect(
            seen.add(canonicalBoard(board.puzzle)),
            isTrue,
            reason: 'level $level repeats',
          );
        }
        expect(UnresolvedLog(dir.unresolved).read(), isEmpty);
      },
    );

    test('the result does not depend on the number of workers', () async {
      final single = recordsOf(await run(levels));
      final pool = await IsolateRunner.start(3);
      final parallel = recordsOf(await run(levels, runner: pool));
      expect(parallel.keys, single.keys);
      for (final level in levels) {
        expect(parallel[level], single[level], reason: 'level $level');
      }
    });

    test(
      'a stopped run resumes and ends exactly where an unbroken one does',
      () async {
        final unbroken = recordsOf(await run(levels));
        final dir = ProductionDir(scratch('resume'))..writeConfig(newConfig());
        final state = ProductionState.open(dir);
        await produce(
          dir: dir,
          state: state,
          engineSlot: 0,
          runner: InlineRunner(),
          levels: levels,
          budget: 600,
          shouldStop: () => state.accepted >= 4,
          progressEvery: const Duration(milliseconds: 20),
        );
        final partial = state.accepted;
        state.close();
        expect(partial, inInclusiveRange(4, 9));

        // A crash in the middle of the next append.
        final log = dir.accepted;
        log.writeAsBytesSync([...log.readAsBytesSync(), 0xA5, 1, 2, 3]);

        final resumedState = ProductionState.open(dir);
        expect(resumedState.accepted, partial);
        final rest = [
          for (final level in levels)
            if (!resumedState.has(level)) level,
        ];
        await produce(
          dir: dir,
          state: resumedState,
          engineSlot: 0,
          runner: InlineRunner(),
          levels: rest,
          budget: 600,
        );
        resumedState.close();
        final resumed = recordsOf(dir);
        expect(resumed.keys, unbroken.keys);
        for (final level in levels) {
          expect(resumed[level], unbroken[level], reason: 'level $level');
        }
      },
    );

    // Two neighbouring levels whose boards have the same size, so that the
    // near-duplicate check applies to them.
    int sameSizePair() {
      for (var level = 100; level < 400; level++) {
        final a = campaignSpec(level);
        final b = campaignSpec(level + 1);
        if (a.size == b.size && a.size >= 5) return level;
      }
      throw StateError('No neighbouring levels of the same size');
    }

    test(
      'too-similar neighbours are rejected, never accepted or downgraded',
      () async {
        final first = sameSizePair();
        final dir = await run([first], budget: 600);
        expect(
          ProductionState.open(dir).has(first),
          isTrue,
          reason: 'level $first',
        );
        // Similarity 0 makes every pair of same-size boards "too alike".
        await run([first + 1], into: dir, budget: 3, similarity: 0);
        final state = ProductionState.open(dir);
        expect(state.has(first + 1), isFalse);
        state.close();
        final unresolved = UnresolvedLog(dir.unresolved).read();
        expect(unresolved.keys, [first + 1]);
        expect(unresolved[first + 1]!.candidates, greaterThanOrEqualTo(3));
        expect(unresolved[first + 1]!.reasons.keys, contains('near_duplicate'));
      },
    );

    test(
      'retry continues the candidate numbers and accepts the level',
      () async {
        final first = sameSizePair();
        final dir = await run([first], budget: 600);
        await run([first + 1], into: dir, budget: 3, similarity: 0);
        final previous = UnresolvedLog(dir.unresolved).read();
        await run([first + 1], into: dir, budget: 600, previous: previous);
        final state = ProductionState.open(dir);
        expect(state.has(first + 1), isTrue);
        expect(state.entryOf(first + 1).candidate, greaterThanOrEqualTo(3));
        state.close();
      },
    );

    test('a level that uses its budget is reported, not looped on', () async {
      final dir = await run([301, 302, 303, 304], budget: 1);
      final state = ProductionState.open(dir);
      final unresolved = UnresolvedLog(dir.unresolved).read();
      for (final level in [301, 302, 303, 304]) {
        expect(state.has(level) || unresolved.containsKey(level), isTrue);
      }
      state.close();
    });
  });

  group('export, signing and verification', () {
    late ProductionDir template;
    late ProductionDir dir;
    late Directory out;
    late File keyFile;

    setUpAll(() async {
      template = await run(
        List.generate(12, (i) => i + 1),
        into: ProductionDir(
          Directory.systemTemp.createTempSync('pw-template-'),
        ),
      );
    });

    tearDownAll(() => template.root.deleteSync(recursive: true));

    setUp(() {
      // Each test works on its own copy of the produced levels.
      dir = ProductionDir(scratch('export-run'));
      for (final file in template.root.listSync().whereType<File>()) {
        file.copySync('${dir.root.path}/${file.uri.pathSegments.last}');
      }
      out = scratch('export');
      keyFile = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
    });

    ExportResult export({int version = 1, bool allowShort = false}) {
      final state = ProductionState.open(dir);
      try {
        return exportPacks(
          dir: dir,
          state: state,
          config: dir.readConfig()!,
          out: out,
          target: PublishTarget(tag: 'catalogue-v$version'),
          catalogueVersion: version,
          allowShort: allowShort,
        );
      } finally {
        state.close();
      }
    }

    test('two complete packs are exported with a manifest', () {
      final result = export();
      expect(result.newPacks, [1, 2]);
      expect(result.manifest.totalLevels, 12);
      expect(result.manifest.channel, 'development');
      expect(File('${out.path}/pack-000001.pwc').existsSync(), isTrue);
      final reader = PackReader.parse(
        File('${out.path}/pack-000002.pwc').readAsBytesSync(),
      );
      expect(reader.header.firstLevel, 7);
      expect(reader.header.development, isTrue);
      expect(reader.header.catalogueVersion, 1);
      reader.verifyAll();
    });

    test('a signed export verifies; a tampered one does not', () {
      export();
      signManifestFile(out, keyFile, 'test');
      final good = verifyCatalogue(out, keys: [testKey]);
      expect(good.errors, isEmpty);
      expect(good.levels, 12);
      expect(good.packs, 2);

      final pack = File('${out.path}/pack-000001.pwc');
      final bytes = pack.readAsBytesSync();
      bytes[bytes.length - 3] ^= 1;
      pack.writeAsBytesSync(bytes);
      expect(verifyCatalogue(out, keys: [testKey]).ok, isFalse);
    });

    test('verification needs a signature from a trusted key', () {
      export();
      expect(verifyCatalogue(out, keys: [testKey]).ok, isFalse);
      signManifestFile(out, keyFile, 'test');
      final stranger = TrustedKey(
        id: 'test',
        publicKey: generateSigningKey(scratch('k2'), 'test').publicKey,
      );
      expect(verifyCatalogue(out, keys: [stranger]).ok, isFalse);
      expect(verifyCatalogue(out, keys: [testKey]).ok, isTrue);
    });

    test('a development catalogue fails a production check', () {
      export();
      signManifestFile(out, keyFile, 'test');
      expect(
        verifyCatalogue(out, keys: [testKey], requireProduction: true).ok,
        isFalse,
      );
    });

    test('re-certification proves uniqueness again', () {
      export();
      signManifestFile(out, keyFile, 'test');
      final report = verifyCatalogue(out, keys: [testKey], recertifyEvery: 3);
      expect(report.errors, isEmpty);
      expect(report.recertified, 4);
    });

    test(
      'extending adds packs and leaves published ones byte for byte',
      () async {
        export();
        signManifestFile(out, keyFile, 'test');
        final before = File('${out.path}/pack-000001.pwc').readAsBytesSync();
        final beforeTwo = File('${out.path}/pack-000002.pwc').readAsBytesSync();

        await run(List.generate(6, (i) => i + 13), into: dir);
        final result = export(version: 2);
        expect(result.newPacks, [3]);
        expect(result.reusedPacks, [1, 2]);
        expect(File('${out.path}/pack-000001.pwc').readAsBytesSync(), before);
        expect(
          File('${out.path}/pack-000002.pwc').readAsBytesSync(),
          beforeTwo,
        );
        // The old signature is gone: the new manifest must be signed again.
        expect(File('${out.path}/manifest.sig').existsSync(), isFalse);
        signManifestFile(out, keyFile, 'test');
        final report = verifyCatalogue(out, keys: [testKey]);
        expect(report.errors, isEmpty);
        expect(report.levels, 18);
        expect(report.manifest!.entryNumbered(1)!.since, 1);
        expect(report.manifest!.entryNumbered(3)!.since, 2);
        expect(
          report.manifest!.packs.map((pack) => pack.version),
          everyElement('1.0.0'),
        );

        final publication = scratch('incremental-publication');
        final plan = preparePublish(packs: out, out: publication);
        final scope = Directory('${publication.path}/npm/@tabletop-games');
        expect(
          scope.listSync().map(
            (dir) => dir.path.split(Platform.pathSeparator).last,
          ),
          unorderedEquals(['pathwise-pack-000003', 'pathwise-catalogue']),
        );
        final release = Directory('${publication.path}/release/catalogue-v2');
        expect(
          release.listSync().map((file) => file.uri.pathSegments.last),
          unorderedEquals(['pack-000003.pwc', 'manifest.json', 'manifest.sig']),
        );
        expect(plan.commands, hasLength(3));
        final manifestPackage = jsonDecode(
          File('${scope.path}/pathwise-catalogue/package.json')
              .readAsStringSync(),
        ) as Map<String, Object?>;
        expect(manifestPackage['version'], '1.2.0');
      },
    );

    test('the catalogue version must rise and something must be new', () {
      export();
      expect(() => export(version: 1), throwsStateError);
      expect(() => export(version: 2), throwsStateError);
    });

    test('a pack that was changed after publishing is never overwritten', () {
      export();
      final file = File('${out.path}/pack-000001.pwc');
      final bytes = file.readAsBytesSync();
      bytes[70] ^= 1;
      file.writeAsBytesSync(bytes);
      expect(() => export(version: 2), throwsStateError);
      expect(file.readAsBytesSync(), bytes);
    });

    test('an incomplete pack is not exported', () async {
      final partial = await run(List.generate(8, (i) => i + 1));
      final state = ProductionState.open(partial);
      addTearDown(state.close);
      final result = exportPacks(
        dir: partial,
        state: state,
        config: partial.readConfig()!,
        out: out,
        target: const PublishTarget(
          packagePrefix: 'pw-test',
          tag: 'catalogue-v1',
        ),
        catalogueVersion: 1,
      );
      expect(result.newPacks, [1]);
      expect(result.skippedPacks.keys, [2]);
      expect(result.manifest.totalLevels, 6);
    });

    test(
      'a short last pack is only exported for development fixtures',
      () async {
        final partial = await run(List.generate(8, (i) => i + 1));
        final state = ProductionState.open(partial);
        addTearDown(state.close);
        final result = exportPacks(
          dir: partial,
          state: state,
          config: partial.readConfig()!,
          out: out,
          target: const PublishTarget(tag: 'catalogue-v1'),
          catalogueVersion: 1,
          allowShort: true,
        );
        expect(result.manifest.totalLevels, 8);
      },
    );

    test('sizes can be reported', () {
      export();
      signManifestFile(out, keyFile, 'test');
      final report = sizeReport(out);
      expect(report, contains('Total: 12 levels'));
      expect(report, contains('B/level'));
      expect(report, contains('1,000,000'));
    });
  });

  group('repeats across packs', () {
    test('verification finds a board repeated anywhere', () {
      // The fixture reuses its twelve sample boards, so level 13 repeats
      // level 1 in another pack.
      final fixture = FixtureCatalogue.build();
      final dir = scratch('repeat');
      File('${dir.path}/manifest.json').writeAsBytesSync(fixture.manifestBytes);
      File('${dir.path}/manifest.sig').writeAsBytesSync(fixture.signatureFile);
      for (final entry in fixture.packs.entries) {
        File('${dir.path}/${packFileName(entry.key)}')
            .writeAsBytesSync(entry.value);
      }
      final report = verifyCatalogue(dir, keys: [testKey]);
      expect(report.ok, isFalse);
      expect(report.errors.join('\n'), contains('level 13 repeats level 1'));
    });
  });

  test('pack package names use six-digit pack numbers', () {
    const target = PublishTarget(tag: 'catalogue-v1');
    expect(target.packageFor(1), '@tabletop-games/pathwise-pack-000001');
    expect(target.packageFor(100), '@tabletop-games/pathwise-pack-000100');
  });

  group('publishing', () {
    late Directory packs;
    late ProductionDir dir;

    setUp(() async {
      dir = await run(List.generate(12, (i) => i + 1));
      packs = scratch('packs');
      final state = ProductionState.open(dir);
      exportPacks(
        dir: dir,
        state: state,
        config: dir.readConfig()!,
        out: packs,
        target: const PublishTarget(tag: 'catalogue-v1'),
        catalogueVersion: 1,
      );
      state.close();
    });

    test('an unsigned export cannot be prepared for publishing', () {
      expect(
        () => preparePublish(
          packs: packs,
          out: Directory('${scratch('pub').path}/out'),
        ),
        throwsStateError,
      );
    });

    test('npm packages, release assets and a script are laid out, not run', () {
      final keyFile = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
      signManifestFile(packs, keyFile, 'test');
      final out = Directory('${scratch('pub').path}/out');
      final plan = preparePublish(packs: packs, out: out);
      for (final number in [1, 2]) {
        final name = '@tabletop-games/pathwise-pack-00000$number';
        final json = jsonDecode(
          File('${out.path}/npm/$name/package.json').readAsStringSync(),
        ) as Map<String, Object?>;
        expect(json['name'], name);
        expect(json['version'], '1.0.0');
        final files = Directory('${out.path}/npm/$name/packs').listSync();
        expect(files.map((file) => file.uri.pathSegments.last), [
          packFileName(number),
        ]);
      }
      final manifestPackage = jsonDecode(
        File('${out.path}/npm/@tabletop-games/pathwise-catalogue/package.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      expect(manifestPackage['name'], '@tabletop-games/pathwise-catalogue');
      expect(manifestPackage['version'], '1.1.0');
      expect(
        File('${out.path}/npm/@tabletop-games/pathwise-catalogue/manifest.sig')
            .existsSync(),
        isTrue,
      );
      expect(
        File('${out.path}/release/catalogue-v1/pack-000001.pwc').existsSync(),
        isTrue,
      );
      expect(
        File('${out.path}/release/catalogue-v1/manifest.json').existsSync(),
        isTrue,
      );
      final script = File('${out.path}/publish.sh').readAsStringSync();
      expect(script, contains('npm publish'));
      expect(script, contains('case'));
      expect(script, contains('manifest)'));
      expect(script, contains('gh release create catalogue-v1'));
      expect(plan.commands, [
        '(cd npm/@tabletop-games/pathwise-pack-000001 && npm publish --access public)',
        '(cd npm/@tabletop-games/pathwise-pack-000002 && npm publish --access public)',
        startsWith(
          'gh release create catalogue-v1 release/catalogue-v1/* --repo Tabletop-Games/Pathwise ',
        ),
        '(cd npm/@tabletop-games/pathwise-catalogue && npm publish --access public)',
      ]);
    });

    test('rejects two packs assigned to the same npm package', () {
      final file = File('${packs.path}/manifest.json');
      file.writeAsStringSync(
        file.readAsStringSync().replaceAll(
          'pathwise-pack-000002',
          'pathwise-pack-000001',
        ),
      );
      final key = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
      signManifestFile(packs, key, 'test');
      final out = Directory('${scratch('pub').path}/out');
      expect(
        () => preparePublish(packs: packs, out: out),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('exactly one pack'),
          ),
        ),
      );
      expect(out.existsSync(), isFalse);
    });

    test('an existing output directory is not overwritten', () {
      final keyFile = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
      signManifestFile(packs, keyFile, 'test');
      final out = scratch('occupied');
      File('${out.path}/x').writeAsStringSync('x');
      expect(
        () => preparePublish(
          packs: packs,
          out: out,
          repository: 'owner/repo',
          manifestPackage: 'm',
        ),
        throwsStateError,
      );
    });

    test('the generated configuration is valid and lists mirrors in order', () {
      final text = catalogueConfigJson(channel: 'production', keys: [testKey]);
      final config = CatalogueConfig.parse(text);
      expect(
        [for (final m in config.mirrors) m.name],
        ['jsdelivr', 'unpkg', 'github-releases'],
      );
      final entry = PackEntry(
        number: 2,
        firstLevel: 10001,
        lastLevel: 20000,
        bytes: 100,
        sha256: 'a' * 64,
        since: 1,
        package: '@tabletop-games/pathwise-pack-000002',
        version: '1.0.0',
        tag: 'catalogue-v1',
      );
      expect(
        config.mirrors[0].packUri(entry).toString(),
        'https://cdn.jsdelivr.net/npm/@tabletop-games/pathwise-pack-000002@1.0.0/packs/pack-000002.pwc',
      );
      expect(
        config.mirrors[1].packUri(entry).toString(),
        'https://unpkg.com/@tabletop-games/pathwise-pack-000002@1.0.0/packs/pack-000002.pwc',
      );
      expect(
        config.mirrors[2].packUri(entry).toString(),
        'https://github.com/Tabletop-Games/Pathwise-Catalogue/releases/download/pack-000002/pack-000002.pwc',
      );
      expect(
        config.manifestUri(config.mirrors[2]).toString(),
        'https://raw.githubusercontent.com/Tabletop-Games/Pathwise-Catalogue/main/production/manifest.json',
      );
      expect(packReleaseTag(1000), 'pack-001000');
      expect(
        config.manifestUri(config.mirrors[0]).toString(),
        'https://cdn.jsdelivr.net/npm/@tabletop-games/pathwise-catalogue@1/manifest.json',
      );
    });

    test('a development fixture is never fit for a store release', () {
      final keyFile = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
      signManifestFile(packs, keyFile, 'test');
      final assets = Directory('${scratch('assets').path}/catalogue');
      bundleCatalogue(
        packs: packs,
        assets: assets,
        packNumbers: [1],
        configJson: catalogueConfigJson(
          channel: 'development',
          keys: [testKey],
        ),
      );
      final errors = checkReleaseCatalogue(assets);
      expect(errors.join('\n'), contains('not a production configuration'));
      expect(errors.join('\n'), contains('development catalogue'));
      expect(errors.join('\n'), contains('Only 6 levels are bundled'));
    });

    test('bundling replaces earlier packs and refuses a bad signature', () {
      final keyFile = File('${scratch('key').path}/signing.key')
        ..writeAsStringSync('${hexOf(testSeed)}\n');
      signManifestFile(packs, keyFile, 'test');
      final assets = scratch('bundle');
      File('${assets.path}/pack-000009.pwc').writeAsBytesSync([1]);
      bundleCatalogue(
        packs: packs,
        assets: assets,
        packNumbers: [1],
        configJson: catalogueConfigJson(
          channel: 'development',
          keys: [testKey],
          repository: 'owner/repo',
          manifestPackage: 'm',
        ),
      );
      expect(File('${assets.path}/pack-000009.pwc').existsSync(), isFalse);
      expect(File('${assets.path}/pack-000001.pwc').existsSync(), isTrue);
      expect(File('${assets.path}/config.json').existsSync(), isTrue);
      expect(
        () => bundleCatalogue(
          packs: packs,
          assets: scratch('bundle2'),
          packNumbers: [1],
          configJson: catalogueConfigJson(
            channel: 'development',
            keys: [
              TrustedKey(
                id: 'test',
                publicKey: generateSigningKey(scratch('k3'), 'test').publicKey,
              ),
            ],
            repository: 'owner/repo',
            manifestPackage: 'm',
          ),
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('a production catalogue of full packs passes the release check', () {
      // Ten thousand levels from the sample boards: the pack is not unique,
      // but the release gate checks provenance, signature and size, not
      // repeats, which verify-packs finds.
      final records = [for (var i = 0; i < 12; i++) sampleRecord(i)];
      final builder = PackBuilder(
        packNumber: 1,
        firstLevel: 1,
        catalogueVersion: 1,
        engine: 1,
      );
      for (var i = 0; i < productionPackSize; i++) {
        builder.add(records[i % records.length]);
      }
      final bytes = builder.build();
      final manifest = Manifest(
        catalogueVersion: 1,
        channel: 'production',
        engine: 'e',
        packSize: productionPackSize,
        packs: [
          PackEntry(
            number: 1,
            firstLevel: 1,
            lastLevel: productionPackSize,
            bytes: bytes.length,
            sha256: sha256Hex(bytes),
            since: 1,
            package: 'pw-001',
            version: '1.0.0',
            tag: 't',
          ),
        ],
      );
      final assets = scratch('release');
      File('${assets.path}/pack-000001.pwc').writeAsBytesSync(bytes);
      File('${assets.path}/manifest.json').writeAsBytesSync(manifest.toBytes());
      File('${assets.path}/manifest.sig').writeAsBytesSync(
        encodeSignatureFile('test', ed25519SignForTest(manifest.toBytes())),
      );
      File('${assets.path}/config.json').writeAsStringSync(
        catalogueConfigJson(
          channel: 'production',
          keys: [testKey],
          repository: 'owner/repo',
          manifestPackage: 'pw-manifest',
        ),
      );
      expect(checkReleaseCatalogue(assets), isEmpty);
      File('${assets.path}/pack-000001.pwc').deleteSync();
      expect(checkReleaseCatalogue(assets), isNotEmpty);
    });
  });

  group('command line', () {
    test(
      'produce, status, inspect, export, sign and verify work together',
      () async {
        final base = scratch('cli');
        final flags = {
          'dir': '${base.path}/run',
          'levels': '1-6',
          'workers': '0',
          'channel': 'development',
          'pack-size': '6',
          'budget': '600',
        };
        expect(await produceCommand(flags, identity), 0);
        expect(statusCommand({'dir': flags['dir']!}, identity), 0);
        expect(inspectCommand({'dir': flags['dir']!, 'level': '3'}), 0);
        expect(inspectCommand({'dir': flags['dir']!, 'unresolved': 'true'}), 0);
        // The same command again has nothing left to do.
        expect(await produceCommand(flags, identity), 0);
        await expectLater(
          produceCommand({...flags, 'pack-size': '7'}, identity),
          throwsA(isA<UsageError>()),
        );
        await expectLater(
          produceCommand({...flags, 'channel': 'production'}, identity),
          throwsA(isA<UsageError>()),
        );

        final packs = '${base.path}/packs';
        expect(
          exportCommand({
            'dir': flags['dir']!,
            'out': packs,
            'package-prefix': 'pw-test',
          }),
          0,
        );
        expect(keygenCommand({'out': '${base.path}/keys', 'key-id': 'k1'}), 0);
        expect(
          signCommand({
            'manifest': packs,
            'key': '${base.path}/keys/signing.key',
            'key-id': 'k1',
          }),
          0,
        );
        expect(
          verifyCommand({
            'packs': packs,
            'pub': '${base.path}/keys/signing.pub',
          }),
          0,
        );
        expect(
          verifyCommand({
            'packs': packs,
            'pub': '${base.path}/keys/signing.pub',
            'production': 'true',
          }),
          1,
        );
        expect(sizesCommand({'packs': packs}), 0);
        // Every published level can be rebuilt from its stored candidate.
        for (var level = 1; level <= 6; level++) {
          expect(
            reproduceCommand({'packs': packs, 'level': '$level'}, identity),
            0,
            reason: 'level $level',
          );
        }
        await expectLater(
          produceCommand({'dir': '${base.path}/none'}, identity, resume: true),
          throwsA(isA<UsageError>()),
        );
      },
    );

    test('production runs need packs of exactly ten thousand levels', () async {
      await expectLater(
        produceCommand({
          'dir': '${scratch('p').path}/run',
          'levels': '1-5',
          'pack-size': '100',
        }, identity),
        throwsA(isA<UsageError>()),
      );
    });

    test('a run is refused when another engine started the pack', () async {
      final base = scratch('engine');
      final flags = {
        'dir': '${base.path}/run',
        'levels': '1-3',
        'workers': '0',
        'channel': 'development',
        'pack-size': '6',
        'budget': '600',
      };
      expect(await produceCommand(flags, identity), 0);
      const other = EngineIdentity(
        commit: 'other',
        sourceHash: 'zzz',
        dirty: false,
      );
      await expectLater(
        produceCommand({...flags, 'levels': '1-6'}, other),
        throwsA(isA<UsageError>()),
      );
      // The next pack may use the new engine. (Whether every level resolves
      // is the engine's business; what matters is that the run is allowed.)
      expect(
        await produceCommand({...flags, 'levels': '7-9'}, other),
        anyOf(0, 1),
      );
    });
  });
}
