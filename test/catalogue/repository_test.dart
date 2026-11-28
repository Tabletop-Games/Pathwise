import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack_store.dart';
import 'package:pathwise/catalogue/repository.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';

import '../support/catalogue_fixture.dart';

void main() {
  late FixtureCatalogue fixture;
  late Directory root;
  late DirectoryPackStore store;

  setUp(() {
    fixture = FixtureCatalogue.build();
    root = scratch('repo');
    store = DirectoryPackStore(root);
  });

  PackCatalogue open0({FixtureCatalogue? from, bool production = false}) =>
      PackCatalogue(
        config: (from ?? fixture).config,
        store: store,
        assets: assetsOf(from ?? fixture),
        requireProduction: production,
      );

  test('bundled levels load without a network or the generator', () async {
    final catalogue = open0();
    await catalogue.open();
    expect(catalogue.ready, isTrue);
    expect(catalogue.installedThrough, 20);
    for (var level = 1; level <= 20; level++) {
      expect(catalogue.availability(level), LevelAvailability.available);
      final board = await catalogue.load(level);
      expect(board.puzzle.size, greaterThan(1));
      expect(board.profile, isNotNull);
    }
  });

  test('a level is the same board every time and on every device', () async {
    final a = open0();
    await a.open();
    final b = PackCatalogue(
      config: fixture.config,
      store: DirectoryPackStore(scratch('repo2')),
      assets: assetsOf(fixture),
    );
    await b.open();
    for (var level = 1; level <= 20; level++) {
      final first = await a.load(level);
      final again = await a.load(level);
      final other = await b.load(level);
      expect(rawBoard(first.puzzle), rawBoard(again.puzzle));
      expect(rawBoard(first.puzzle), rawBoard(other.puzzle));
      expect(first.solution, other.solution);
    }
  });

  test('levels beyond the bundled pack are listed but not available', () async {
    final catalogue = open0();
    await catalogue.open();
    expect(catalogue.availability(21), LevelAvailability.needsDownload);
    expect(catalogue.availability(60), LevelAvailability.needsDownload);
    expect(catalogue.availability(61), LevelAvailability.notPublished);
    expect(catalogue.availability(0), LevelAvailability.notPublished);
    expect(catalogue.availability(1000001), LevelAvailability.notPublished);
    expect(catalogue.nextMissingPack, 2);
    await expectLater(
      catalogue.load(21),
      throwsA(
        isA<LevelUnavailable>().having(
          (e) => e.availability,
          'availability',
          LevelAvailability.needsDownload,
        ),
      ),
    );
  });

  test('installing a pack makes its levels available, atomically', () async {
    final catalogue = open0();
    await catalogue.open();
    var changes = 0;
    catalogue.changes.listen((_) => changes++);
    final entry = fixture.manifest.entryNumbered(2)!;
    await catalogue.install(entry, fixture.packs[2]!);
    await Future<void>.delayed(Duration.zero);
    expect(changes, 1);
    expect(catalogue.installedThrough, 40);
    expect(catalogue.availability(21), LevelAvailability.available);
    expect((await catalogue.load(40)).solution, isNotEmpty);
    expect(await store.installed(), {2});
    // Nothing is left in staging.
    expect(Directory('${root.path}/tmp').listSync(), isEmpty);
  });

  test('installed packs survive a restart and stay offline', () async {
    final first = open0();
    await first.open();
    await first.install(fixture.manifest.entryNumbered(2)!, fixture.packs[2]!);
    final second = open0();
    await second.open();
    expect(second.installedThrough, 40);
    expect((await second.load(25)).puzzle.size, greaterThan(1));
  });

  test('a pack that does not match the manifest is never installed', () async {
    final catalogue = open0();
    await catalogue.open();
    final entry = fixture.manifest.entryNumbered(2)!;
    final bad = Uint8List.fromList(fixture.packs[2]!)..[100] ^= 1;
    await expectLater(
      catalogue.install(entry, bad),
      throwsA(isA<CatalogueFormatException>()),
    );
    await expectLater(
      catalogue.install(entry, fixture.packs[3]!),
      throwsA(isA<CatalogueFormatException>()),
    );
    await expectLater(
      catalogue.install(
        entry,
        Uint8List.sublistView(fixture.packs[2]!, 0, 100),
      ),
      throwsA(isA<CatalogueFormatException>()),
    );
    expect(await store.installed(), isEmpty);
    expect(catalogue.availability(21), LevelAvailability.needsDownload);
  });

  test('a pack from another channel is refused', () async {
    final production = FixtureCatalogue.build(channel: 'production');
    final catalogue = PackCatalogue(
      config: production.config,
      store: store,
      assets: assetsOf(production),
    );
    await catalogue.open();
    final entry = production.manifest.entryNumbered(2)!;
    // A development pack with the production pack's checksum is impossible;
    // check the channel rule directly with a matching development pack.
    final dev = FixtureCatalogue.build();
    final devEntry = PackEntry(
      number: 2,
      firstLevel: entry.firstLevel,
      lastLevel: entry.lastLevel,
      bytes: dev.packs[2]!.length,
      sha256: sha256Hex(dev.packs[2]!),
      since: 1,
      package: entry.package,
      version: entry.version,
      tag: entry.tag,
    );
    await expectLater(
      catalogue.install(devEntry, dev.packs[2]!),
      throwsA(isA<CatalogueFormatException>()),
    );
  });

  test('a damaged installed pack is removed and fetched again', () async {
    final catalogue = open0();
    await catalogue.open();
    await catalogue.install(
      fixture.manifest.entryNumbered(2)!,
      fixture.packs[2]!,
    );
    final file = File('${root.path}/packs/${packFileName(2)}');
    final bytes = file.readAsBytesSync();
    bytes[bytes.length - 5] ^= 0xFF;
    file.writeAsBytesSync(bytes);

    final reopened = open0();
    await reopened.open();
    await expectLater(reopened.load(30), throwsA(isA<LevelUnavailable>()));
    expect(reopened.availability(30), LevelAvailability.needsDownload);
    expect(await store.installed(), isEmpty);
    // The bundled levels are untouched.
    expect((await reopened.load(5)).puzzle.size, greaterThan(1));
  });

  test('a missing installed file becomes a download, not a crash', () async {
    final catalogue = open0();
    await catalogue.open();
    await catalogue.install(
      fixture.manifest.entryNumbered(2)!,
      fixture.packs[2]!,
    );
    File('${root.path}/packs/${packFileName(2)}').deleteSync();
    final reopened = open0();
    await reopened.open();
    expect(reopened.availability(30), LevelAvailability.needsDownload);
  });

  test(
    'the player can remove a downloaded pack but not a bundled one',
    () async {
      final catalogue = open0();
      await catalogue.open();
      await catalogue.install(
        fixture.manifest.entryNumbered(2)!,
        fixture.packs[2]!,
      );
      await catalogue.uninstall(2);
      expect(catalogue.availability(30), LevelAvailability.needsDownload);
      await catalogue.uninstall(1);
      expect(catalogue.availability(5), LevelAvailability.available);
    },
  );

  group('manifests', () {
    test(
      'a newer manifest that extends the catalogue is adopted and kept',
      () async {
        final catalogue = open0();
        await catalogue.open();
        final bigger = FixtureCatalogue.build(packCount: 4, version: 2);
        final signed = verifyManifest(
          bigger.manifestBytes,
          bigger.signatureFile,
          [testKey],
        );
        expect(await catalogue.adopt(signed), isTrue);
        expect(catalogue.availability(61), LevelAvailability.needsDownload);
        final reopened = open0();
        await reopened.open();
        expect(reopened.manifest!.catalogueVersion, 2);
        expect(reopened.availability(61), LevelAvailability.needsDownload);
      },
    );

    test('an older manifest is ignored: no rollback', () async {
      final catalogue = open0();
      await catalogue.open();
      final newer = FixtureCatalogue.build(packCount: 4, version: 5);
      await catalogue.adopt(
        verifyManifest(newer.manifestBytes, newer.signatureFile, [testKey]),
      );
      final older = FixtureCatalogue.build(packCount: 3, version: 2);
      expect(
        await catalogue.adopt(
          verifyManifest(older.manifestBytes, older.signatureFile, [testKey]),
        ),
        isFalse,
      );
      expect(catalogue.manifest!.catalogueVersion, 5);
    });

    test('a manifest that rewrites a published pack is refused', () async {
      final catalogue = open0();
      await catalogue.open();
      final entries = [
        for (final pack in fixture.manifest.packs)
          pack.number == 2
              ? PackEntry(
                  number: 2,
                  firstLevel: pack.firstLevel,
                  lastLevel: pack.lastLevel,
                  bytes: pack.bytes,
                  sha256: 'b' * 64,
                  since: 1,
                  package: pack.package,
                  version: pack.version,
                  tag: pack.tag,
                )
              : pack,
      ];
      final manifest = Manifest(
        catalogueVersion: 9,
        channel: 'development',
        engine: 'x',
        packSize: 20,
        packs: entries,
      );
      final bytes = manifest.toBytes();
      final signed = verifyManifest(
        bytes,
        encodeSignatureFile('test', ed25519SignForTest(bytes)),
        [testKey],
      );
      await expectLater(
        catalogue.adopt(signed),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(catalogue.manifest!.catalogueVersion, 1);
    });

    test('a manifest signed by an untrusted key is never adopted', () {
      final forged = FixtureCatalogue.build(seed: otherSeed, version: 9);
      expect(
        () => verifyManifest(forged.manifestBytes, forged.signatureFile, [
          testKey,
        ]),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('a stored manifest that no longer verifies is ignored', () async {
      final catalogue = open0();
      await catalogue.open();
      await store.writeManifest(Uint8List.fromList([1, 2, 3]), Uint8List(5));
      final reopened = open0();
      await reopened.open();
      expect(reopened.manifest!.catalogueVersion, 1);
      expect(reopened.availability(5), LevelAvailability.available);
    });

    test('a production-only build refuses a development catalogue', () async {
      final catalogue = open0(production: true);
      await expectLater(
        catalogue.open(),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test(
      'a production catalogue is accepted by a production-only build',
      () async {
        final production = FixtureCatalogue.build(channel: 'production');
        final catalogue = open0(from: production, production: true);
        await catalogue.open();
        expect(catalogue.ready, isTrue);
        expect(catalogue.manifest!.isProduction, isTrue);
      },
    );
  });

  test('without any bundled catalogue nothing is ready', () async {
    final catalogue = PackCatalogue(
      config: CatalogueConfig.offline(),
      store: store,
      assets: (_) async => null,
    );
    await catalogue.open();
    expect(catalogue.ready, isFalse);
    expect(catalogue.installedThrough, 0);
    expect(catalogue.availability(1), LevelAvailability.notPublished);
    await expectLater(catalogue.load(1), throwsA(isA<LevelUnavailable>()));
  });

  group('the store', () {
    test('partial downloads are never visible as packs', () async {
      await store.appendPartial('pack-000002.pwc.abc', [1, 2, 3]);
      expect(await store.installed(), isEmpty);
      expect(await store.read(2), isNull);
      expect(await store.readPartial('pack-000002.pwc.abc'), [1, 2, 3]);
      await store.appendPartial('pack-000002.pwc.abc', [4]);
      expect(await store.readPartial('pack-000002.pwc.abc'), [1, 2, 3, 4]);
      await store.discardPartial('pack-000002.pwc.abc');
      expect(await store.readPartial('pack-000002.pwc.abc'), isEmpty);
    });

    test('a write that never finished leaves nothing behind', () async {
      await store.installed();
      File('${root.path}/tmp/pack-000002.pwc.0').writeAsBytesSync([1, 2, 3]);
      final reopened = DirectoryPackStore(root);
      expect(await reopened.installed(), isEmpty);
      expect(Directory('${root.path}/tmp').listSync(), isEmpty);
    });

    test('the manifest and its signature are stored together', () async {
      await store.writeManifest(
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList([9, 8]),
      );
      final (manifest, signature) = (await store.readManifest())!;
      expect(manifest, [1, 2, 3]);
      expect(signature, [9, 8]);
    });

    test('installed bytes add up', () async {
      await store.install(2, Uint8List(10));
      await store.install(3, Uint8List(25));
      expect(await store.installedBytes(), 35);
    });
  });
}
