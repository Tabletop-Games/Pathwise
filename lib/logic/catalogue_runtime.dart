import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../catalogue/bytes.dart';
import '../catalogue/config.dart';
import '../catalogue/download.dart';
import '../catalogue/pack_store.dart';
import '../catalogue/repository.dart';
import '../catalogue/sync.dart';
import 'puzzle.dart';

/// Set for store releases. The app then plays only a production-certified,
/// signed catalogue and never a development fixture or generated levels.
const requireProductionCatalogue = bool.fromEnvironment(
  'PATHWISE_REQUIRE_PRODUCTION_CATALOGUE',
);

/// Lets a release-mode build use a development catalogue, such as a CI build
/// that is only checked for compiling and never shipped.
const allowDevelopmentCatalogue = bool.fromEnvironment(
  'PATHWISE_ALLOW_DEVELOPMENT_CATALOGUE',
);

/// A catalogue that serves nothing, with the reason. A release build without a
/// production catalogue uses it, so a fixture or a generated campaign is never
/// shipped by accident.
final class LockedCatalogue implements CampaignCatalogue {
  const LockedCatalogue(this.reason);

  final String reason;

  @override
  int get installedThrough => 0;

  @override
  LevelAvailability availability(int level) => LevelAvailability.notPublished;

  @override
  Future<VerifiedPuzzle> load(int level) =>
      Future.error(LevelUnavailable(level, LevelAvailability.notPublished, reason));
}

/// The catalogue and downloader the app runs with.
///
/// [catalogue] is null only in builds that may generate the campaign at run
/// time (debug and profile builds with no catalogue bundled).
final class CatalogueRuntime {
  const CatalogueRuntime({this.catalogue, this.sync, this.note});

  final CampaignCatalogue? catalogue;
  final CatalogueSync? sync;

  /// Why the catalogue is missing or locked, for logs and the developer view.
  final String? note;

  /// A runtime with no catalogue, for tests and tools.
  static const none = CatalogueRuntime();

  static const _storage = MethodChannel('com.shenmareparas.pathwise/storage');

  static Future<Directory> _directory() async {
    try {
      final path = await _storage.invokeMethod<String>('catalogueDirectory');
      if (path != null) return Directory('$path/catalogue');
    } on MissingPluginException {
      // Not on Android: a debug run on another host.
    }
    return Directory.systemTemp.createTemp('pathwise-catalogue-');
  }

  static Future<Uint8List?> _asset(String path) async {
    try {
      final data = await rootBundle.load(path);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } on FlutterError {
      return null;
    }
  }

  /// Opens the bundled catalogue and any downloaded packs.
  static Future<CatalogueRuntime> open({
    required bool Function() isOnline,
    bool? requireProduction,
    AssetLoader? assets,
    PackStore? store,
    PackFetcher? fetcher,
  }) async {
    final strict =
        requireProduction ??
        (requireProductionCatalogue ||
            (kReleaseMode && !allowDevelopmentCatalogue));
    final load = assets ?? _asset;
    try {
      final configBytes = await load('assets/catalogue/config.json');
      final config = configBytes == null
          ? CatalogueConfig.offline()
          : CatalogueConfig.parse(utf8.decode(configBytes));
      if (strict && !config.isProduction) {
        return const CatalogueRuntime(
          catalogue: LockedCatalogue(
            'This build was not given a production level catalogue.',
          ),
          note: 'no production catalogue',
        );
      }
      final packs = store ?? DirectoryPackStore(await _directory());
      final catalogue = PackCatalogue(
        config: config,
        store: packs,
        assets: load,
        requireProduction: strict,
      );
      await catalogue.open();
      if (!catalogue.ready) {
        return strict
            ? const CatalogueRuntime(
                catalogue: LockedCatalogue(
                  'This build does not include its levels.',
                ),
                note: 'no bundled catalogue',
              )
            : const CatalogueRuntime(note: 'no bundled catalogue');
      }
      final sync = config.canDownload
          ? CatalogueSync(
              catalogue: catalogue,
              downloader: MirrorDownloader(
                fetcher: fetcher ?? HttpPackFetcher(),
                config: config,
                store: packs,
              ),
              isOnline: isOnline,
            )
          : null;
      return CatalogueRuntime(catalogue: catalogue, sync: sync);
    } on CatalogueFormatException catch (error) {
      return strict
          ? CatalogueRuntime(
              catalogue: LockedCatalogue(
                'The level catalogue in this build is not valid.',
              ),
              note: error.message,
            )
          : CatalogueRuntime(note: error.message);
    }
  }
}
