import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/pack_store.dart';
import 'package:pathwise/catalogue/repository.dart';
import 'package:pathwise/logic/catalogue_runtime.dart';

import '../support/catalogue_fixture.dart';

void main() {
  Future<CatalogueRuntime> open(
    AssetLoader assets, {
    required bool production,
  }) => CatalogueRuntime.open(
    isOnline: () => true,
    requireProduction: production,
    assets: assets,
    store: DirectoryPackStore(scratch('runtime')),
    fetcher: FakeFetcher(),
  );

  group('a development build', () {
    test('plays a development catalogue and downloads more', () async {
      final fixture = FixtureCatalogue.build();
      final runtime = await open(
        assetsOf(fixture, withConfig: true),
        production: false,
      );
      expect(runtime.catalogue, isA<PackCatalogue>());
      expect(runtime.sync, isNotNull);
      expect(runtime.catalogue!.installedThrough, 20);
    });

    test('with nothing bundled generates the campaign at run time', () async {
      final runtime = await open((_) async => null, production: false);
      expect(runtime.catalogue, isNull);
      expect(runtime.sync, isNull);
    });

    test('a bundled catalogue with no configuration cannot be trusted', () async {
      final fixture = FixtureCatalogue.build();
      final runtime = await open(
        (path) async =>
            path.endsWith('config.json') ? null : assetsOf(fixture)(path),
        production: false,
      );
      // With no trusted key the manifest cannot be verified, so it is not used.
      expect(runtime.catalogue, isNull);
      expect(runtime.note, isNotNull);
    });
  });

  group('a store release', () {
    test('refuses a development catalogue', () async {
      final fixture = FixtureCatalogue.build();
      final runtime = await open(
        assetsOf(fixture, withConfig: true),
        production: true,
      );
      expect(runtime.catalogue, isA<LockedCatalogue>());
      await expectLater(
        runtime.catalogue!.load(1),
        throwsA(isA<LevelUnavailable>()),
      );
      expect(
        runtime.catalogue!.availability(1),
        LevelAvailability.notPublished,
      );
    });

    test('refuses a build with no catalogue at all', () async {
      final runtime = await open((_) async => null, production: true);
      expect(runtime.catalogue, isA<LockedCatalogue>());
      expect(runtime.sync, isNull);
    });

    test('plays a production catalogue', () async {
      final fixture = FixtureCatalogue.build(channel: 'production');
      final runtime = await open(
        assetsOf(fixture, withConfig: true),
        production: true,
      );
      expect(runtime.catalogue, isA<PackCatalogue>());
      expect((await runtime.catalogue!.load(1)).puzzle.size, greaterThan(1));
    });

    test('refuses a catalogue that does not verify', () async {
      final forged = FixtureCatalogue.build(channel: 'production');
      final other = FixtureCatalogue.build(
        channel: 'production',
        seed: otherSeed,
      );
      final assets = assetsOf(forged, withConfig: true);
      final runtime = await open(
        (path) async => path.endsWith('manifest.sig')
            ? assetsOf(other)(path)
            : assets(path),
        production: true,
      );
      expect(runtime.catalogue, isA<LockedCatalogue>());
    });
  });

  test(
    'a release build is strict unless a development catalogue is allowed',
    () {
      // The defaults in a test run are neither flag, and tests are not release
      // builds, so the flags exist and default to off.
      expect(requireProductionCatalogue, isFalse);
      expect(allowDevelopmentCatalogue, isFalse);
    },
  );
}
