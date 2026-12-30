import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'bytes.dart';
import 'config.dart';
import 'manifest.dart';
import 'pack.dart';
import 'pack_store.dart';

/// A response to one fetch. [resumed] is true when [body] starts at the
/// offset that was asked for.
final class FetchResponse {
  const FetchResponse({
    required this.status,
    required this.body,
    this.resumed = true,
  });

  final int status;
  final Stream<List<int>> body;
  final bool resumed;
}

/// Fetches bytes over the network. Tests replace it with a fake; the app uses
/// [HttpPackFetcher].
abstract interface class PackFetcher {
  Future<FetchResponse> get(Uri uri, {int offset = 0});
}

/// [PackFetcher] over `dart:io` with timeouts and `Range` support.
final class HttpPackFetcher implements PackFetcher {
  HttpPackFetcher({
    this.connectTimeout = const Duration(seconds: 12),
    this.idleTimeout = const Duration(seconds: 25),
  });

  final Duration connectTimeout;
  final Duration idleTimeout;

  Stream<List<int>> _body(
    HttpClientResponse response,
    HttpClient client,
  ) async* {
    try {
      yield* response.timeout(idleTimeout);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<FetchResponse> get(Uri uri, {int offset = 0}) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client.getUrl(uri).timeout(connectTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Pathwise-catalogue');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      }
      final response = await request.close().timeout(idleTimeout);
      final resumed = offset == 0
          ? response.statusCode == 200
          : response.statusCode == 206 &&
                (response.headers.value(HttpHeaders.contentRangeHeader) ?? '')
                    .startsWith('bytes $offset-');
      final body = _body(response, client);
      return FetchResponse(
        status: response.statusCode,
        body: body,
        resumed: resumed,
      );
    } on Object {
      client.close(force: true);
      rethrow;
    }
  }
}

/// Every mirror failed. [attempts] lists what went wrong on each.
final class DownloadFailure implements Exception {
  const DownloadFailure(this.message, this.attempts);
  final String message;
  final List<String> attempts;

  @override
  String toString() => '$message (${attempts.join('; ')})';
}

/// The most a manifest or signature file may weigh.
const _maxSmallFile = 1 << 20;

/// Downloads the manifest and packs from the configured mirrors in order.
///
/// A failure on one mirror moves on to the next. Packs are immutable, so a
/// partly downloaded pack carries over to another mirror and resumes where it
/// stopped. Nothing is installed here: the caller verifies the bytes first.
final class MirrorDownloader {
  MirrorDownloader({
    required this.fetcher,
    required this.config,
    required this.store,
  });

  final PackFetcher fetcher;
  final CatalogueConfig config;
  final PackStore store;

  Future<Uint8List> _small(Uri uri) async {
    final response = await fetcher.get(uri);
    if (response.status != 200) {
      unawaited(response.body.drain<void>().catchError((Object _) {}));
      throw HttpException('HTTP ${response.status}', uri: uri);
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.body) {
      out.add(chunk);
      if (out.length > _maxSmallFile) {
        throw HttpException('Response is too large', uri: uri);
      }
    }
    return out.takeBytes();
  }

  /// The newest manifest that a trusted key has signed.
  Future<SignedManifest> fetchManifest() async {
    final failures = <String>[];
    for (final mirror in config.mirrors) {
      try {
        final manifest = await _small(config.manifestUri(mirror));
        final signature = await _small(
          config.manifestUri(mirror, signature: true),
        );
        return verifyManifest(manifest, signature, config.keys);
      } on CatalogueFormatException catch (error) {
        failures.add('${mirror.name}: ${error.message}');
      } on Object catch (error) {
        failures.add('${mirror.name}: $error');
      }
    }
    throw DownloadFailure('Could not fetch the catalogue manifest', failures);
  }

  /// The bytes of [pack], checked against the manifest's size and SHA-256.
  Future<Uint8List> fetchPack(
    PackEntry pack, {
    void Function(int received, int total)? onProgress,
  }) async {
    final name = '${pack.file}.${pack.sha256.substring(0, 12)}';
    var data = BytesBuilder(copy: false)..add(await store.readPartial(name));
    if (data.length > pack.bytes) {
      await store.discardPartial(name);
      data = BytesBuilder(copy: false);
    }
    final failures = <String>[];
    // Manifest fallbacks can share a single release URL.
    final tried = <Uri>{};
    for (final mirror in config.mirrors) {
      final uri = mirror.packUri(pack);
      if (!tried.add(uri)) continue;
      try {
        if (data.length < pack.bytes) {
          final response = await fetcher.get(uri, offset: data.length);
          if (response.status != 200 && response.status != 206) {
            unawaited(response.body.drain<void>().catchError((Object _) {}));
            throw HttpException('HTTP ${response.status}');
          }
          if (data.length > 0 && !response.resumed) {
            // The mirror ignored the range and is sending the whole file.
            await store.discardPartial(name);
            data = BytesBuilder(copy: false);
          }
          await for (final chunk in response.body) {
            if (data.length + chunk.length > pack.bytes) {
              await store.discardPartial(name);
              data = BytesBuilder(copy: false);
              throw const FormatException('Pack is larger than announced');
            }
            data.add(chunk);
            await store.appendPartial(name, chunk);
            onProgress?.call(data.length, pack.bytes);
          }
        }
        if (data.length != pack.bytes) {
          throw const FormatException('Download ended early');
        }
        final bytes = data.toBytes();
        if (sha256Hex(bytes) != pack.sha256) {
          await store.discardPartial(name);
          data = BytesBuilder(copy: false);
          throw const FormatException('Checksum does not match the manifest');
        }
        await store.discardPartial(name);
        return bytes;
      } on Object catch (error) {
        failures.add('${mirror.name}: $error');
      }
    }
    throw DownloadFailure('Could not download ${pack.file}', failures);
  }
}

/// Checks a downloaded or bundled pack against its manifest entry and returns
/// a reader. Throws [CatalogueFormatException] on any mismatch.
PackReader verifyPack(PackEntry entry, Uint8List bytes, {Manifest? manifest}) {
  if (bytes.length != entry.bytes) {
    throw const CatalogueFormatException('Pack size does not match');
  }
  if (sha256Hex(bytes) != entry.sha256) {
    throw const CatalogueFormatException('Pack checksum does not match');
  }
  final reader = PackReader.parse(bytes);
  final header = reader.header;
  if (header.packNumber != entry.number ||
      header.firstLevel != entry.firstLevel ||
      header.count != entry.count) {
    throw const CatalogueFormatException('Pack contents do not match');
  }
  if (manifest != null && header.development == manifest.isProduction) {
    throw const CatalogueFormatException('Pack channel does not match');
  }
  reader.verifyBlocks();
  return reader;
}
