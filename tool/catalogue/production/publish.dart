import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/versions.dart';

import 'export.dart';

const clientCatalogueRepository = 'Tabletop-Games/Pathwise-Catalogue';
const _encoder = JsonEncoder.withIndent('  ');

/// Both manifest sources resolve packs through the same immutable release.
String catalogueConfigJson({
  required String channel,
  required List<TrustedKey> keys,
  String repository = clientCatalogueRepository,
}) {
  final config = {
    'channel': channel,
    'trustedKeys': [
      for (final key in keys) {'id': key.id, 'publicKey': hexOf(key.publicKey)},
    ],
    'manifest': {'package': '', 'version': '', 'tag': 'main'},
    'mirrors': [
      for (final (name, base) in [
        (
          'github-releases',
          'https://raw.githubusercontent.com/$repository/main',
        ),
        ('jsdelivr-github', 'https://cdn.jsdelivr.net/gh/$repository@main'),
      ])
        {
          'name': name,
          'manifestUrl': '$base/production/{file}',
          'packUrl':
              'https://github.com/$repository/releases/download/{packTag}/{file}',
        },
    ],
  };
  // Parsing it back checks every template before it is written.
  final text = '${_encoder.convert(config)}\n';
  CatalogueConfig.parse(text);
  return text;
}

/// Preview per-release assets locally. The dedicated publisher verifies
/// the signed export and its append-only history before creating drafts.
void preparePublish({required Directory packs, required Directory out}) {
  final manifestFile = File('${packs.path}/manifest.json');
  final signatureFile = File('${packs.path}/manifest.sig');
  if (!manifestFile.existsSync() || !signatureFile.existsSync()) {
    throw StateError('Sign the manifest first: manifest.sig is missing');
  }
  final manifest = Manifest.parse(manifestFile.readAsBytesSync());
  final fresh = [
    for (final pack in manifest.packs)
      if (pack.since == manifest.catalogueVersion) pack,
  ];
  if (fresh.isEmpty) {
    throw StateError(
      'No new packs for catalogue version ${manifest.catalogueVersion}',
    );
  }
  final tag = fresh.first.tag;
  final packages = <String>{};
  for (final pack in manifest.packs) {
    if (!packages.add(pack.package)) {
      throw StateError('Package ${pack.package} must hold exactly one pack');
    }
    if (pack.version != packPackageVersion) {
      throw StateError(
        'Pack ${pack.number} must use format-compatible version $packPackageVersion',
      );
    }
    if ((pack.since == manifest.catalogueVersion) != (pack.tag == tag)) {
      throw StateError('Release tag $tag must identify exactly the new packs');
    }
  }
  if (out.existsSync() && out.listSync().isNotEmpty) {
    throw StateError('${out.path} is not empty. Use a new directory.');
  }
  for (final entry in fresh) {
    final bytes = File('${packs.path}/${entry.file}').readAsBytesSync();
    verifyPack(entry, bytes, manifest: manifest);
    final dir = Directory('${out.path}/${packReleaseTag(entry.number)}')
      ..createSync(recursive: true);
    File('${dir.path}/${entry.file}').writeAsBytesSync(bytes);
    File('${dir.path}/SHA256SUMS')
        .writeAsStringSync('${entry.sha256}  ${entry.file}\n');
  }
}

/// Copies the signed catalogue into the app's assets: the manifest, its
/// signature, [packNumbers] and a configuration. Removes the pack files that
/// were bundled before, so the app ships exactly what was asked for.
List<String> bundleCatalogue({
  required Directory packs,
  required Directory assets,
  required List<int> packNumbers,
  required String configJson,
}) {
  final manifest = Manifest.parse(
    File('${packs.path}/manifest.json').readAsBytesSync(),
  );
  final config = CatalogueConfig.parse(configJson);
  final signed = verifyManifest(
    File('${packs.path}/manifest.json').readAsBytesSync(),
    File('${packs.path}/manifest.sig').readAsBytesSync(),
    config.keys,
  );
  assets.createSync(recursive: true);
  for (final file in assets.listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    if (name.startsWith('pack-') &&
        (name.endsWith('.pwlp') || name.endsWith('.pwc')))
      file.deleteSync();
  }
  final written = <String>[];
  for (final number in packNumbers) {
    final entry = manifest.entryNumbered(number);
    if (entry == null) {
      throw StateError('Pack $number is not in the manifest');
    }
    final bytes = File('${packs.path}/${entry.file}').readAsBytesSync();
    verifyPack(entry, bytes, manifest: signed.manifest);
    File('${assets.path}/${entry.file}').writeAsBytesSync(bytes);
    written.add(entry.file);
  }
  File('${packs.path}/manifest.json').copySync('${assets.path}/manifest.json');
  File('${packs.path}/manifest.sig').copySync('${assets.path}/manifest.sig');
  File('${assets.path}/config.json').writeAsStringSync(configJson);
  return written;
}

/// Everything wrong with the catalogue bundled in [assets] for a store
/// release. Empty means it is fit to ship.
List<String> checkReleaseCatalogue(Directory assets) {
  final errors = <String>[];
  final configFile = File('${assets.path}/config.json');
  final manifestFile = File('${assets.path}/manifest.json');
  final signatureFile = File('${assets.path}/manifest.sig');
  if (!configFile.existsSync() ||
      !manifestFile.existsSync() ||
      !signatureFile.existsSync()) {
    return [
      'assets/catalogue needs config.json, manifest.json and manifest.sig. '
          'Run validate_catalogue bundle.',
    ];
  }
  final CatalogueConfig config;
  try {
    config = CatalogueConfig.parse(configFile.readAsStringSync());
  } on CatalogueFormatException catch (error) {
    return ['config.json: ${error.message}'];
  }
  if (!config.isProduction)
    errors.add('config.json is not a production configuration');
  if (config.keys.isEmpty) errors.add('config.json trusts no signing key');
  if (config.mirrors.isEmpty) errors.add('config.json lists no mirrors');
  final SignedManifest signed;
  try {
    signed = verifyManifest(
      manifestFile.readAsBytesSync(),
      signatureFile.readAsBytesSync(),
      config.keys,
    );
  } on CatalogueFormatException catch (error) {
    return [...errors, 'manifest: ${error.message}'];
  }
  final manifest = signed.manifest;
  if (!manifest.isProduction)
    errors.add('The manifest is a development catalogue');
  var bundled = 0;
  var contiguous = true;
  for (final entry in manifest.packs) {
    final file = File('${assets.path}/${entry.file}');
    if (!file.existsSync()) {
      contiguous = false;
      continue;
    }
    if (!contiguous)
      errors.add('${entry.file} is bundled after a missing pack');
    try {
      final reader = verifyPack(
        entry,
        file.readAsBytesSync(),
        manifest: manifest,
      );
      if (reader.header.development)
        errors.add('${entry.file} is a development pack');
      bundled += entry.count;
    } on CatalogueFormatException catch (error) {
      errors.add('${entry.file}: ${error.message}');
    }
  }
  if (bundled < bundledLevels) {
    errors.add(
      'Only $bundled levels are bundled; a release needs at least '
      '$bundledLevels.',
    );
  }
  if (manifest.packSize != productionPackSize) {
    errors.add('Pack size is ${manifest.packSize}, not $productionPackSize');
  }
  return errors;
}
