import 'dart:convert';

import 'bytes.dart';
import 'manifest.dart';

/// One place packs can be downloaded from. Mirrors are tried in the order the
/// configuration lists them.
///
/// Pack templates also support `{packTag}`, derived from the pack number. A pack
/// template must pin a version or a tag, so the bytes behind a URL never
/// change.
final class MirrorConfig {
  const MirrorConfig({
    required this.name,
    required this.manifestUrl,
    required this.packUrl,
  });

  final String name;
  final String manifestUrl;
  final String packUrl;

  factory MirrorConfig.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const CatalogueFormatException('A mirror must be an object');
    }
    final name = json['name'];
    final manifest = json['manifestUrl'];
    final pack = json['packUrl'];
    if (name is! String || manifest is! String || pack is! String) {
      throw const CatalogueFormatException(
        'A mirror needs name, manifestUrl and packUrl',
      );
    }
    final mirror = MirrorConfig(
      name: name,
      manifestUrl: manifest,
      packUrl: pack,
    );
    mirror._validate();
    return mirror;
  }

  void _validate() {
    if (manifestUrl.contains('{packTag}'))
      throw CatalogueFormatException('A manifest has no pack number');
    for (final template in [manifestUrl, packUrl]) {
      if (!template.startsWith('https://')) {
        throw CatalogueFormatException('Mirror "$name" must use https');
      }
      final unknown = RegExp(r'\{(\w+)\}')
          .allMatches(template)
          .map((m) => m.group(1))
          .where(
            (p) =>
                !const {'package', 'version', 'tag', 'file'}.contains(p) &&
                !(template == packUrl && p == 'packTag'),
          );
      if (unknown.isNotEmpty) {
        throw CatalogueFormatException(
          'Mirror "$name" uses unknown placeholder {${unknown.first}}',
        );
      }
    }
    if (!packUrl.contains('{file}') ||
        !(packUrl.contains('{version}') ||
            packUrl.contains('{tag}') ||
            packUrl.contains('{packTag}'))) {
      throw CatalogueFormatException(
        'Mirror "$name" pack URL must contain {file} and pin {version}, {tag} or {packTag}',
      );
    }
    if (packUrl.contains('latest') || packUrl.contains('@next')) {
      throw CatalogueFormatException(
        'Mirror "$name" pack URL must not use a moving reference',
      );
    }
  }

  static String _fill(String template, Map<String, String> values) {
    var out = template;
    values.forEach((key, value) => out = out.replaceAll('{$key}', value));
    return out;
  }

  /// The version-pinned URL of [pack] on this mirror.
  Uri packUri(PackEntry pack) => Uri.parse(
    _fill(packUrl, {
      'package': pack.package,
      'version': pack.version,
      'tag': pack.tag,
      'packTag': packReleaseTag(pack.number),
      'file': pack.file,
    }),
  );
}

/// Where the manifest lives. Unlike packs it moves: the app asks for the
/// newest one and then checks its signature.
final class ManifestLocation {
  const ManifestLocation({
    required this.package,
    required this.version,
    required this.tag,
  });

  final String package;
  final String version;
  final String tag;
}

/// Everything the app needs to find and trust the catalogue. It is data, not
/// code: it ships in `assets/catalogue/config.json` and is written by
/// `tool/validate_catalogue.dart bundle`.
final class CatalogueConfig {
  CatalogueConfig({
    required this.channel,
    required Iterable<TrustedKey> keys,
    required Iterable<MirrorConfig> mirrors,
    required this.manifest,
  }) : keys = List.unmodifiable(keys),
       mirrors = List.unmodifiable(mirrors) {
    if (channel != 'production' && channel != 'development') {
      throw CatalogueFormatException('Unknown channel "$channel"');
    }
  }

  /// A configuration with no keys and no mirrors: nothing downloads, and only
  /// bundled packs are used.
  CatalogueConfig.offline()
    : channel = 'development',
      keys = const [],
      mirrors = const [],
      manifest = const ManifestLocation(package: '', version: '', tag: '');

  final String channel;
  final List<TrustedKey> keys;
  final List<MirrorConfig> mirrors;
  final ManifestLocation manifest;

  bool get isProduction => channel == 'production';
  bool get canDownload => keys.isNotEmpty && mirrors.isNotEmpty;

  Uri manifestUri(MirrorConfig mirror, {bool signature = false}) {
    final file = signature ? 'manifest.sig' : 'manifest.json';
    return Uri.parse(
      MirrorConfig._fill(mirror.manifestUrl, {
        'package': manifest.package,
        'version': manifest.version,
        'tag': manifest.tag,
        'file': file,
      }),
    );
  }

  factory CatalogueConfig.parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const CatalogueFormatException('Config is not valid JSON');
    }
    if (json is! Map<String, Object?>) {
      throw const CatalogueFormatException('Config must be an object');
    }
    final keys = json['trustedKeys'];
    final mirrors = json['mirrors'];
    final manifest = json['manifest'];
    if (keys is! List ||
        mirrors is! List ||
        manifest is! Map<String, Object?>) {
      throw const CatalogueFormatException(
        'Config needs trustedKeys, mirrors and manifest',
      );
    }
    String field(String name) {
      final value = manifest[name];
      if (value is String) return value;
      throw CatalogueFormatException('manifest.$name must be a string');
    }

    return CatalogueConfig(
      channel: json['channel'] is String
          ? json['channel']! as String
          : 'development',
      keys: [
        for (final key in keys)
          if (key is Map<String, Object?> &&
              key['id'] is String &&
              key['publicKey'] is String)
            TrustedKey.fromHex(
              key['id']! as String,
              key['publicKey']! as String,
            )
          else
            throw const CatalogueFormatException('Bad trusted key'),
      ],
      mirrors: [for (final mirror in mirrors) MirrorConfig.fromJson(mirror)],
      manifest: ManifestLocation(
        package: field('package'),
        version: field('version'),
        tag: field('tag'),
      ),
    );
  }
}
