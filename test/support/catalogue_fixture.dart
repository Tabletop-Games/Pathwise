import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/ed25519.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/catalogue/repository.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/engine/spec.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';

/// A signing seed for tests only. It signs nothing outside the test suite.
final Uint8List testSeed = Uint8List.fromList(List.generate(32, (i) => i + 1));
final Uint8List otherSeed = Uint8List.fromList(
  List.generate(32, (i) => 200 - i),
);

TrustedKey get testKey =>
    TrustedKey(id: 'test', publicKey: ed25519PublicKey(testSeed));

/// Levels that between them have walls, ice, a gate and a portal.
const sampleLevels = [1, 6, 14, 25, 33, 47, 70, 95, 110, 150, 185, 260];

List<VerifiedPuzzle>? _samples;

/// Certified boards from the real generator, generated once per test run.
List<VerifiedPuzzle> sampleBoards() => _samples ??= [
  for (final level in sampleLevels) generatePuzzle(campaignSpec(level)),
];

Uint8List sampleRecord(int level) {
  final boards = sampleBoards();
  return encodeLevel(
    boards[level % boards.length],
    candidate: level % 4096,
    style: CheckpointStyle.standard,
  );
}

/// A small signed catalogue built in memory.
final class FixtureCatalogue {
  FixtureCatalogue._({
    required this.manifest,
    required this.manifestBytes,
    required this.signatureFile,
    required this.packs,
    required this.config,
  });

  final Manifest manifest;
  final Uint8List manifestBytes;
  final Uint8List signatureFile;
  final Map<int, Uint8List> packs;
  final CatalogueConfig config;

  static const manifestUrl = 'https://one.example.test/manifest';

  static FixtureCatalogue build({
    int packCount = 3,
    int packSize = 20,
    String channel = 'development',
    int version = 1,
    Uint8List? seed,
    CatalogueConfig? configOverride,
  }) {
    final packs = <int, Uint8List>{};
    final entries = <PackEntry>[];
    for (var number = 1; number <= packCount; number++) {
      final first = firstLevelOfPack(number, packSize);
      final builder = PackBuilder(
        packNumber: number,
        firstLevel: first,
        catalogueVersion: 1,
        engine: 42,
        development: channel == 'development',
      );
      for (var i = 0; i < packSize; i++) {
        builder.add(sampleRecord(first + i));
      }
      final bytes = builder.build();
      packs[number] = bytes;
      entries.add(
        PackEntry(
          number: number,
          firstLevel: first,
          lastLevel: first + packSize - 1,
          bytes: bytes.length,
          sha256: sha256Hex(bytes),
          since: 1,
          package: 'pw-cat-001',
          version: '1.0.0',
          tag: 'catalogue-v1',
        ),
      );
    }
    final manifest = Manifest(
      catalogueVersion: version,
      channel: channel,
      engine: 'test-engine',
      packSize: packSize,
      packs: entries,
    );
    final bytes = manifest.toBytes();
    final signature = ed25519Sign(seed ?? testSeed, bytes);
    return FixtureCatalogue._(
      manifest: manifest,
      manifestBytes: bytes,
      signatureFile: encodeSignatureFile('test', signature),
      packs: packs,
      config:
          configOverride ??
          CatalogueConfig(
            channel: channel,
            keys: [testKey],
            mirrors: const [
              MirrorConfig(
                name: 'one',
                manifestUrl:
                    'https://one.example.test/{package}/{version}/{file}',
                packUrl:
                    'https://one.example.test/{package}/{version}/packs/{file}',
              ),
              MirrorConfig(
                name: 'two',
                manifestUrl:
                    'https://two.example.test/{package}/{version}/{file}',
                packUrl:
                    'https://two.example.test/{package}/{version}/packs/{file}',
              ),
            ],
            manifest: const ManifestLocation(
              package: 'pw-manifest',
              version: '1',
              tag: 'latest',
            ),
          ),
    );
  }

  /// Serves this catalogue from [fetcher] on every mirror.
  void serve(FakeFetcher fetcher) {
    for (final mirror in config.mirrors) {
      fetcher.files[config.manifestUri(mirror)] = manifestBytes;
      fetcher.files[config.manifestUri(mirror, signature: true)] =
          signatureFile;
      for (final pack in manifest.packs) {
        fetcher.files[mirror.packUri(pack)] = packs[pack.number]!;
      }
    }
  }
}

/// A network that serves files from memory, with failures on demand.
final class FakeFetcher implements PackFetcher {
  final Map<Uri, Uint8List> files = {};

  /// Requests, in order, as `uri@offset`.
  final List<String> requests = [];

  /// Hosts that answer every request with this HTTP status.
  final Map<String, int> statusByHost = {};

  /// Hosts that cut a download after this many bytes, once.
  final Map<String, int> cutAfter = {};

  /// Hosts that corrupt the first byte of everything they serve.
  final Set<String> corruptHosts = {};

  /// When set, requests wait for it before answering.
  Completer<void>? gate;

  /// Whether hosts honour `Range` requests.
  bool honourRange = true;

  @override
  Future<FetchResponse> get(Uri uri, {int offset = 0}) async {
    requests.add('${uri.host}${uri.path}@$offset');
    if (gate != null) await gate!.future;
    final status = statusByHost[uri.host];
    if (status != null) {
      return FetchResponse(status: status, body: const Stream.empty());
    }
    var bytes = files[uri];
    if (bytes == null) {
      return FetchResponse(status: 404, body: const Stream.empty());
    }
    if (corruptHosts.contains(uri.host)) {
      bytes = Uint8List.fromList(bytes)..[bytes.length ~/ 2] ^= 0xFF;
    }
    final start = honourRange ? offset : 0;
    final body = bytes.sublist(start);
    final cut = cutAfter.remove(uri.host);
    Stream<List<int>> stream() async* {
      if (cut != null && cut < body.length) {
        yield body.sublist(0, cut);
        throw const SocketException('connection reset');
      }
      for (var i = 0; i < body.length; i += 1024) {
        yield body.sublist(i, i + 1024 > body.length ? body.length : i + 1024);
      }
    }

    return FetchResponse(
      status: offset > 0 && honourRange ? 206 : 200,
      body: stream(),
      resumed: offset == 0 || honourRange,
    );
  }
}

/// A scratch directory removed when the test ends.
Directory scratch(String name) {
  final dir = Directory.systemTemp.createTempSync('pathwise-$name-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// Rotates a board a quarter turn, for symmetry tests.
Puzzle rotated(Puzzle p) {
  int map(int cell) {
    final x = cell % p.size;
    final y = cell ~/ p.size;
    return x * p.size + (p.size - 1 - y);
  }

  return Puzzle(
    p.size,
    [for (final cell in p.checkpoints) map(cell)],
    walls: [for (final (a, b) in p.walls) (map(a), map(b))],
    iceTiles: [for (final cell in p.iceTiles) map(cell)],
    gate: p.gate == null ? null : (map(p.gate!.$1), map(p.gate!.$2)),
    portal: p.portal == null ? null : (map(p.portal!.$1), map(p.portal!.$2)),
  );
}

/// Signs [bytes] with the test key, for building manifests by hand.
Uint8List ed25519SignForTest(List<int> bytes) => ed25519Sign(testSeed, bytes);

/// A configuration that cannot download.
abstract final class CatalogueConfigOffline {
  static final CatalogueConfig config = CatalogueConfig.offline();
}

/// Assets as the app bundles them: the manifest and the [bundled] packs.
AssetLoader assetsOf(
  FixtureCatalogue fixture, {
  Set<int> bundled = const {1},
  bool withConfig = false,
}) {
  final files = <String, Uint8List>{
    if (withConfig)
      'assets/catalogue/config.json': Uint8List.fromList(
        utf8.encode(configJsonOf(fixture)),
      ),
    'assets/catalogue/manifest.json': fixture.manifestBytes,
    'assets/catalogue/manifest.sig': fixture.signatureFile,
    for (final number in bundled)
      'assets/catalogue/${packFileName(number)}': fixture.packs[number]!,
  };
  return (path) async => files[path];
}

/// The `config.json` text for [fixture], as the app would bundle it.
String configJsonOf(FixtureCatalogue fixture) => jsonEncode({
  'channel': fixture.config.channel,
  'trustedKeys': [
    for (final key in fixture.config.keys)
      {'id': key.id, 'publicKey': hexOf(key.publicKey)},
  ],
  'manifest': {
    'package': fixture.config.manifest.package,
    'version': fixture.config.manifest.version,
    'tag': fixture.config.manifest.tag,
  },
  'mirrors': [
    for (final mirror in fixture.config.mirrors)
      {
        'name': mirror.name,
        'manifestUrl': mirror.manifestUrl,
        'packUrl': mirror.packUrl,
      },
  ],
});
