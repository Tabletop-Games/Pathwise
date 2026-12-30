import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/ed25519.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/versions.dart';

import '../support/catalogue_fixture.dart';

PackEntry entry(int number, {int size = 100, int? last, String? sha}) =>
    PackEntry(
      number: number,
      firstLevel: firstLevelOfPack(number, size),
      lastLevel: last ?? firstLevelOfPack(number, size) + size - 1,
      bytes: 1000,
      sha256: sha ?? 'a' * 64,
      since: 1,
      package: 'pkg-001',
      version: '1.0.0',
      tag: 'v1',
    );

void main() {
  group('numbering', () {
    test('packs map to levels as documented', () {
      expect(packFileName(1), 'pack-000001.pwlp');
      expect(packFileName(100), 'pack-000100.pwlp');
      expect(firstLevelOfPack(1, 10000), 1);
      expect(firstLevelOfPack(100, 10000), 990001);
      expect(packNumberFor(1, 10000), 1);
      expect(packNumberFor(10000, 10000), 1);
      expect(packNumberFor(10001, 10000), 2);
      expect(packNumberFor(1000000, 10000), 100);
    });
  });

  group('manifest', () {
    test('serialises deterministically and parses back', () {
      final manifest = Manifest(
        catalogueVersion: 3,
        channel: 'production',
        engine: 'e',
        packSize: 100,
        packs: [entry(1), entry(2), entry(3, last: 250)],
      );
      final bytes = manifest.toBytes();
      expect(manifest.toBytes(), bytes);
      final back = Manifest.parse(bytes);
      expect(back.catalogueVersion, 3);
      expect(back.isProduction, isTrue);
      expect(back.totalLevels, 250);
      expect(back.packs, manifest.packs);
      expect(back.entryForLevel(1)!.number, 1);
      expect(back.entryForLevel(100)!.number, 1);
      expect(back.entryForLevel(101)!.number, 2);
      expect(back.entryForLevel(250)!.number, 3);
      expect(back.entryForLevel(251), isNull);
      expect(back.entryForLevel(0), isNull);
    });

    test('a layout that does not fit is refused', () {
      Manifest make(List<PackEntry> packs) => Manifest(
        catalogueVersion: 1,
        channel: 'development',
        engine: 'e',
        packSize: 100,
        packs: packs,
      );
      expect(() => make([entry(2)]), throwsA(isA<CatalogueFormatException>()));
      expect(
        () => make([entry(1), entry(3)]),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => make([entry(1, last: 50), entry(2)]),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => make([entry(1, sha: 'xyz')]),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('unknown channels, formats and rules are refused', () {
      final good = jsonDecode(
        utf8.decode(FixtureCatalogue.build().manifestBytes),
      ) as Map<String, Object?>;
      Uint8List patch(String key, Object? value) =>
          Uint8List.fromList(utf8.encode(jsonEncode({...good, key: value})));
      expect(
        () => Manifest.parse(patch('channel', 'beta')),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => Manifest.parse(patch('format', catalogueFormatVersion + 1)),
        throwsA(isA<UnsupportedCatalogueException>()),
      );
      expect(
        () => Manifest.parse(patch('rulesVersion', gameplayRulesVersion + 1)),
        throwsA(isA<UnsupportedCatalogueException>()),
      );
      expect(
        () => Manifest.parse(patch('totalLevels', 5)),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => Manifest.parse(Uint8List.fromList(utf8.encode('{'))),
        throwsA(isA<CatalogueFormatException>()),
      );
    });
  });

  group('signature', () {
    final fixture = FixtureCatalogue.build();
    final trusted = [testKey];

    test('a signed manifest verifies', () {
      final signed = verifyManifest(
        fixture.manifestBytes,
        fixture.signatureFile,
        trusted,
      );
      expect(signed.keyId, 'test');
      expect(signed.manifest.packs.length, 3);
    });

    test('changing one byte of the manifest breaks it', () {
      final bytes = Uint8List.fromList(fixture.manifestBytes);
      final at = bytes.indexOf(0x31); // a digit
      bytes[at] = bytes[at] == 0x31 ? 0x32 : 0x31;
      expect(
        () => verifyManifest(bytes, fixture.signatureFile, trusted),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('a signature by another key is refused', () {
      final other = FixtureCatalogue.build(seed: otherSeed);
      expect(
        () => verifyManifest(other.manifestBytes, other.signatureFile, trusted),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('an unknown key id is refused', () {
      final file = utf8
          .decode(fixture.signatureFile)
          .replaceAll('"test"', '"nobody"');
      expect(
        () => verifyManifest(
          fixture.manifestBytes,
          Uint8List.fromList(utf8.encode(file)),
          trusted,
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('a missing or malformed signature file is refused', () {
      for (final bad in [
        '',
        '{}',
        'not json',
        '{"keyId":"test","algorithm":"rsa","signature":"00"}',
      ]) {
        expect(
          () => verifyManifest(
            fixture.manifestBytes,
            Uint8List.fromList(utf8.encode(bad)),
            trusted,
          ),
          throwsA(isA<CatalogueFormatException>()),
          reason: bad,
        );
      }
    });

    test('the signature covers the exact bytes, not the meaning', () {
      final reformatted = Uint8List.fromList(
        utf8.encode(
          const JsonEncoder().convert(
            jsonDecode(utf8.decode(fixture.manifestBytes)),
          ),
        ),
      );
      expect(
        () => verifyManifest(reformatted, fixture.signatureFile, trusted),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('trusted keys are 32 bytes', () {
      expect(
        () => TrustedKey.fromHex('x', 'abcd'),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        TrustedKey.fromHex(
          'x',
          hexOf(ed25519PublicKey(testSeed)),
        ).publicKey.length,
        32,
      );
    });
  });

  group('configuration', () {
    const goodPack =
        'https://cdn.example.test/{package}@{version}/packs/{file}';
    const goodManifest = 'https://cdn.example.test/{package}@{version}/{file}';

    String configJson({
      String pack = goodPack,
      String manifest = goodManifest,
    }) => jsonEncode({
      'channel': 'production',
      'trustedKeys': [
        {'id': 'k', 'publicKey': hexOf(ed25519PublicKey(testSeed))},
      ],
      'manifest': {'package': 'm', 'version': '1', 'tag': 'latest'},
      'mirrors': [
        {'name': 'cdn', 'manifestUrl': manifest, 'packUrl': pack},
      ],
    });

    test('a valid configuration builds version-pinned URLs', () {
      final config = CatalogueConfig.parse(configJson());
      expect(config.canDownload, isTrue);
      expect(config.isProduction, isTrue);
      final pack = entry(2);
      expect(
        config.mirrors.single.packUri(pack).toString(),
        'https://cdn.example.test/pkg-001@1.0.0/packs/pack-000002.pwlp',
      );
      expect(
        config.manifestUri(config.mirrors.single).toString(),
        'https://cdn.example.test/m@1/manifest.json',
      );
      expect(
        config.manifestUri(config.mirrors.single, signature: true).toString(),
        'https://cdn.example.test/m@1/manifest.sig',
      );
    });

    test('pack URLs must pin a version or tag', () {
      expect(
        () => CatalogueConfig.parse(
          configJson(pack: 'https://cdn.example.test/{package}/packs/{file}'),
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => CatalogueConfig.parse(
          configJson(
            pack: 'https://cdn.example.test/{package}@latest/{version}/{file}',
          ),
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('mirrors must use https and known placeholders', () {
      expect(
        () => CatalogueConfig.parse(
          configJson(pack: 'http://cdn.example.test/{version}/{file}'),
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => CatalogueConfig.parse(
          configJson(
            pack: 'https://cdn.example.test/{version}/{file}/{secret}',
          ),
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
    });

    test('the offline configuration downloads nothing', () {
      final config = CatalogueConfig.offline();
      expect(config.canDownload, isFalse);
      expect(config.isProduction, isFalse);
    });

    test('malformed configurations are refused', () {
      for (final bad in ['', '[]', '{}', '{"trustedKeys":[],"mirrors":[]}']) {
        expect(
          () => CatalogueConfig.parse(bad),
          throwsA(isA<CatalogueFormatException>()),
          reason: bad,
        );
      }
    });
  });
}
