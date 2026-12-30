import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack_store.dart';
import 'package:pathwise/catalogue/repository.dart';
import 'package:pathwise/catalogue/sync.dart';

import '../support/catalogue_fixture.dart';

void main() {
  late FixtureCatalogue fixture;
  late FakeFetcher net;
  late DirectoryPackStore store;
  late Directory root;
  late MirrorDownloader downloader;

  setUp(() {
    fixture = FixtureCatalogue.build(packCount: 5);
    net = FakeFetcher();
    fixture.serve(net);
    root = scratch('download');
    store = DirectoryPackStore(root);
    downloader = MirrorDownloader(
      fetcher: net,
      config: fixture.config,
      store: store,
    );
  });

  group('mirrors', () {
    test('manifest fallback does not retry a shared pack URL', () async {
      final config = fixture.config;
      final first = config.mirrors.first;
      final second = config.mirrors.last;
      final shared = MirrorDownloader(
        fetcher: net,
        store: store,
        config: CatalogueConfig(
          channel: config.channel,
          keys: config.keys,
          manifest: config.manifest,
          mirrors: [
            first,
            MirrorConfig(
              name: second.name,
              manifestUrl: second.manifestUrl,
              packUrl: first.packUrl,
            ),
          ],
        ),
      );
      net.statusByHost['one.example.test'] = 503;
      await shared.fetchManifest();
      net.requests.clear();
      await expectLater(
        shared.fetchPack(fixture.manifest.entryNumbered(2)!),
        throwsA(isA<DownloadFailure>()),
      );
      expect(net.requests, hasLength(1));
    });

    test('the first mirror is used when it works', () async {
      final bytes = await downloader.fetchPack(
        fixture.manifest.entryNumbered(2)!,
      );
      expect(bytes, fixture.packs[2]);
      expect(net.requests.map((r) => r.split('/').first).toSet(), {
        'one.example.test',
      });
    });

    test('a failing mirror falls over to the next', () async {
      net.statusByHost['one.example.test'] = 503;
      final bytes = await downloader.fetchPack(
        fixture.manifest.entryNumbered(2)!,
      );
      expect(bytes, fixture.packs[2]);
      expect(net.requests.first.startsWith('one.example.test'), isTrue);
      expect(net.requests.last.startsWith('two.example.test'), isTrue);
    });

    test('a mirror serving the wrong bytes is not trusted', () async {
      net.corruptHosts.add('one.example.test');
      final bytes = await downloader.fetchPack(
        fixture.manifest.entryNumbered(3)!,
      );
      expect(bytes, fixture.packs[3]);
      expect(sha256Hex(bytes), fixture.manifest.entryNumbered(3)!.sha256);
    });

    test('a missing file on one mirror is a failover, not a failure', () async {
      net.files.remove(
        fixture.config.mirrors.first.packUri(
          fixture.manifest.entryNumbered(2)!,
        ),
      );
      final bytes = await downloader.fetchPack(
        fixture.manifest.entryNumbered(2)!,
      );
      expect(bytes, fixture.packs[2]);
    });

    test('when every mirror fails the failure names each one', () async {
      net.statusByHost['one.example.test'] = 500;
      net.statusByHost['two.example.test'] = 404;
      await expectLater(
        downloader.fetchPack(fixture.manifest.entryNumbered(2)!),
        throwsA(
          isA<DownloadFailure>().having(
            (e) => e.attempts.length,
            'attempts',
            2,
          ),
        ),
      );
    });

    test('a pack larger than announced is rejected', () async {
      final entry = fixture.manifest.entryNumbered(2)!;
      final small = PackEntry(
        number: entry.number,
        firstLevel: entry.firstLevel,
        lastLevel: entry.lastLevel,
        bytes: entry.bytes - 10,
        sha256: entry.sha256,
        since: 1,
        package: entry.package,
        version: entry.version,
        tag: entry.tag,
      );
      await expectLater(
        downloader.fetchPack(small),
        throwsA(isA<DownloadFailure>()),
      );
      expect(
        await store.readPartial(
          '${small.file}.${small.sha256.substring(0, 12)}',
        ),
        isEmpty,
      );
    });
  });

  group('interrupted downloads', () {
    test('a dropped connection resumes from where it stopped', () async {
      final entry = fixture.manifest.entryNumbered(2)!;
      final cut = fixture.packs[2]!.length ~/ 3;
      net.cutAfter['one.example.test'] = cut;
      final bytes = await downloader.fetchPack(entry);
      expect(bytes, fixture.packs[2]);
      final later = net.requests.where((r) => !r.endsWith('@0'));
      expect(later, isNotEmpty);
      expect(later.first.endsWith('@$cut'), isTrue);
    });

    test('a later attempt picks up the partial file left behind', () async {
      final entry = fixture.manifest.entryNumbered(2)!;
      final cut = fixture.packs[2]!.length ~/ 2;
      net.statusByHost['two.example.test'] = 500;
      net.cutAfter['one.example.test'] = cut;
      await expectLater(
        downloader.fetchPack(entry),
        throwsA(isA<DownloadFailure>()),
      );
      final name = '${entry.file}.${entry.sha256.substring(0, 12)}';
      expect((await store.readPartial(name)).length, cut);
      net.requests.clear();
      net.statusByHost.clear();
      final bytes = await downloader.fetchPack(entry);
      expect(bytes, fixture.packs[2]);
      expect(net.requests.first.endsWith('@$cut'), isTrue);
      expect(await store.readPartial(name), isEmpty);
    });

    test('a mirror that ignores Range restarts the download cleanly', () async {
      final entry = fixture.manifest.entryNumbered(2)!;
      net.cutAfter['one.example.test'] = fixture.packs[2]!.length ~/ 3;
      net.honourRange = false;
      final bytes = await downloader.fetchPack(entry);
      expect(bytes, fixture.packs[2]);
    });

    test('a partial file with a bad ending never becomes a pack', () async {
      final entry = fixture.manifest.entryNumbered(2)!;
      final name = '${entry.file}.${entry.sha256.substring(0, 12)}';
      await store.appendPartial(name, List.filled(100, 7));
      final bytes = await downloader.fetchPack(entry);
      expect(bytes, fixture.packs[2]);
    });
  });

  group('manifest fetching', () {
    test('the signed manifest is fetched and verified', () async {
      final signed = await downloader.fetchManifest();
      expect(signed.manifest.packs.length, 5);
    });

    test('a mirror with a forged manifest is skipped', () async {
      final forged = FixtureCatalogue.build(seed: otherSeed, version: 7);
      final mirror = fixture.config.mirrors.first;
      net.files[fixture.config.manifestUri(mirror)] = forged.manifestBytes;
      net.files[fixture.config.manifestUri(mirror, signature: true)] =
          forged.signatureFile;
      final signed = await downloader.fetchManifest();
      expect(signed.manifest.catalogueVersion, 1);
    });

    test('with no mirror reachable the failure says so', () async {
      net.statusByHost['one.example.test'] = 500;
      net.statusByHost['two.example.test'] = 500;
      await expectLater(
        downloader.fetchManifest(),
        throwsA(isA<DownloadFailure>()),
      );
    });
  });

  group('prefetch', () {
    late PackCatalogue catalogue;
    late CatalogueSync sync;
    var online = true;
    var clock = DateTime(2030);

    setUp(() async {
      online = true;
      clock = DateTime(2030);
      catalogue = PackCatalogue(
        config: fixture.config,
        store: store,
        assets: assetsOf(fixture),
      );
      await catalogue.open();
      sync = CatalogueSync(
        catalogue: catalogue,
        downloader: downloader,
        prefetchWindow: 5,
        isOnline: () => online,
        now: () => clock,
      );
    });

    test('nothing downloads while plenty of levels remain', () async {
      await sync.prefetchFor(10);
      expect(net.requests, isEmpty);
      expect(sync.status.phase, SyncPhase.idle);
    });

    test('the next pack downloads when few levels remain', () async {
      await sync.prefetchFor(15);
      expect(catalogue.installedThrough, 40);
      expect(catalogue.availability(25), LevelAvailability.available);
      expect(sync.status.phase, SyncPhase.idle);
    });

    test('progress is reported while downloading', () async {
      final seen = <SyncPhase>[];
      sync.statuses.listen((s) => seen.add(s.phase));
      await sync.prefetchFor(16);
      await Future<void>.delayed(Duration.zero);
      expect(
        seen,
        containsAllInOrder([
          SyncPhase.checking,
          SyncPhase.downloading,
          SyncPhase.idle,
        ]),
      );
    });

    test('concurrent calls share one download', () async {
      net.gate = Completer<void>();
      final a = sync.prefetchFor(16);
      final b = sync.prefetchFor(17);
      final c = sync.retry();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      net.gate!.complete();
      await Future.wait([a, b, c]);
      final packRequests = net.requests.where((r) => r.contains('pack-000002'));
      expect(packRequests.length, 1);
      expect(catalogue.installedThrough, 40);
    });

    test('while offline it waits instead of failing, then resumes', () async {
      online = false;
      await sync.prefetchFor(16);
      expect(sync.status.phase, SyncPhase.waiting);
      expect(net.requests, isEmpty);
      online = true;
      await sync.connectivityChanged(online: true);
      expect(catalogue.installedThrough, 40);
    });

    test(
      'a failed download is not repeated until asked or reconnected',
      () async {
        net.statusByHost['one.example.test'] = 500;
        net.statusByHost['two.example.test'] = 500;
        await sync.prefetchFor(16);
        expect(sync.status.phase, SyncPhase.failed);
        final attempts = net.requests.length;
        await sync.prefetchFor(17);
        await sync.prefetchFor(18);
        expect(net.requests.length, attempts);

        net.statusByHost.clear();
        await sync.connectivityChanged(online: true);
        expect(catalogue.installedThrough, 40);
      },
    );

    test('manual retry works after a failure', () async {
      net.statusByHost['one.example.test'] = 500;
      net.statusByHost['two.example.test'] = 500;
      await sync.prefetchFor(16);
      expect(sync.status.phase, SyncPhase.failed);
      net.statusByHost.clear();
      await sync.retry();
      expect(catalogue.installedThrough, 40);
    });

    test('the automatic retry comes back after the delay', () async {
      net.statusByHost['one.example.test'] = 500;
      net.statusByHost['two.example.test'] = 500;
      await sync.prefetchFor(16);
      net.statusByHost.clear();
      clock = clock.add(const Duration(minutes: 11));
      await sync.prefetchFor(17);
      expect(catalogue.installedThrough, 40);
    });

    test(
      'a corrupt download is never installed and reports a failure',
      () async {
        net.corruptHosts
          ..add('one.example.test')
          ..add('two.example.test');
        await sync.prefetchFor(16);
        expect(sync.status.phase, SyncPhase.failed);
        expect(await store.installed(), isEmpty);
        expect(catalogue.installedThrough, 20);
      },
    );

    test('the last pack ends the chain', () async {
      for (var i = 0; i < 4; i++) {
        await sync.prefetchFor(catalogue.installedThrough - 1);
      }
      expect(catalogue.installedThrough, 100);
      await sync.prefetchFor(99);
      expect(sync.status.phase, SyncPhase.current);
    });

    test('a newer manifest announces more packs', () async {
      final bigger = FixtureCatalogue.build(packCount: 6, version: 2);
      bigger.serve(net);
      for (var i = 0; i < 5; i++) {
        await sync.prefetchFor(catalogue.installedThrough - 1);
        clock = clock.add(const Duration(hours: 7));
      }
      expect(catalogue.installedThrough, 120);
      expect(catalogue.manifest!.catalogueVersion, 2);
    });

    test('ensure() fetches what a waiting player needs', () async {
      await sync.ensure(25);
      expect(catalogue.availability(25), LevelAvailability.available);
      await sync.ensure(25);
      expect(net.requests.where((r) => r.contains('pack-000002')).length, 1);
    });

    test('without a configuration nothing is attempted', () async {
      final offline = CatalogueSync(
        catalogue: PackCatalogue(
          config: CatalogueConfigOffline.config,
          store: store,
          assets: assetsOf(fixture),
        ),
        downloader: downloader,
      );
      await offline.prefetchFor(20);
      await offline.retry();
      expect(net.requests, isEmpty);
    });
  });
}
