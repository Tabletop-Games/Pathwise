import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/versions.dart';

import 'export.dart';

const defaultCatalogueRepository = 'Tabletop-Games/Pathwise';
const clientCatalogueRepository = 'Tabletop-Games/Pathwise-Catalogue';
const defaultManifestPackage = '@tabletop-games/pathwise-catalogue';

const _encoder = JsonEncoder.withIndent('  ');

/// Writes the app's catalogue configuration. [repository] is `OWNER/REPO` of
/// the GitHub repository whose releases mirror the packs; [manifestPackage] is
/// the npm package that carries the manifest.
///
/// The mirror order is the failover order: jsDelivr, UNPKG, GitHub Releases.
String catalogueConfigJson({
  required String channel,
  required List<TrustedKey> keys,
  String repository = clientCatalogueRepository,
  String manifestPackage = defaultManifestPackage,
}) {
  final config = {
    'channel': channel,
    'trustedKeys': [
      for (final key in keys) {'id': key.id, 'publicKey': hexOf(key.publicKey)},
    ],
    'manifest': {
      'package': manifestPackage,
      // A major version range: the newest manifest published under it.
      'version': '1',
      'tag': 'latest',
    },
    'mirrors': [
      {
        'name': 'jsdelivr',
        'manifestUrl':
            'https://cdn.jsdelivr.net/npm/{package}@{version}/{file}',
        'packUrl':
            'https://cdn.jsdelivr.net/npm/{package}@{version}/packs/{file}',
      },
      {
        'name': 'unpkg',
        'manifestUrl': 'https://unpkg.com/{package}@{version}/{file}',
        'packUrl': 'https://unpkg.com/{package}@{version}/packs/{file}',
      },
      {
        'name': 'github-releases',
        'manifestUrl':
            'https://raw.githubusercontent.com/$repository/main/production/{file}',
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

/// What [preparePublish] made.
final class PublishPlan {
  const PublishPlan({required this.directory, required this.commands});
  final Directory directory;
  final List<String> commands;
}

/// Lays out what to publish from the signed export in
/// [packs], into [out]. Nothing is published and no network is used.
///
/// ```
/// out/npm/<package>/            one npm package per newly finalized pack
/// out/npm/<manifestPackage>/    manifest.json and manifest.sig
/// out/release/<tag>/            the new packs plus the manifest, as assets
/// out/publish.sh                the commands, to read and run by hand
/// ```
PublishPlan preparePublish({
  required Directory packs,
  required Directory out,
  String repository = defaultCatalogueRepository,
  String manifestPackage = defaultManifestPackage,
  File? license,
}) {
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
  final packages = {manifestPackage};
  for (final pack in manifest.packs) {
    if (!packages.add(pack.package)) {
      throw StateError('Package ${pack.package} must hold exactly one pack');
    }
    if (pack.version != packPackageVersion) {
      throw StateError(
        'Pack ${pack.number} must use npm version $packPackageVersion',
      );
    }
    if ((pack.since == manifest.catalogueVersion) != (pack.tag == tag)) {
      throw StateError('Release tag $tag must identify exactly the new packs');
    }
  }
  if (out.existsSync() && out.listSync().isNotEmpty) {
    throw StateError('${out.path} is not empty. Use a new directory.');
  }
  final commands = <String>[];
  for (final pack in fresh) {
    final name = pack.package;
    final dir = Directory('${out.path}/npm/$name')..createSync(recursive: true);
    Directory('${dir.path}/packs').createSync();
    File('${packs.path}/${pack.file}')
        .copySync('${dir.path}/packs/${pack.file}');
    _writePackage(
      dir,
      name: name,
      version: pack.version,
      description:
          'Pathwise campaign levels ${pack.firstLevel} to ${pack.lastLevel}. '
          'Immutable data for the Pathwise app.',
      license: license,
    );
    commands.add('(cd npm/$name && npm publish --access public)');
  }

  final manifestVersion = '1.${manifest.catalogueVersion}.0';
  final manifestDir = Directory('${out.path}/npm/$manifestPackage')
    ..createSync(recursive: true);
  manifestFile.copySync('${manifestDir.path}/manifest.json');
  signatureFile.copySync('${manifestDir.path}/manifest.sig');
  _writePackage(
    manifestDir,
    name: manifestPackage,
    version: manifestVersion,
    description:
        'Signed Pathwise catalogue manifest, catalogue version '
        '${manifest.catalogueVersion}.',
    license: license,
    files: const ['manifest.json', 'manifest.sig', 'README.md'],
  );

  final release = Directory('${out.path}/release/$tag')
    ..createSync(recursive: true);
  for (final pack in fresh) {
    File('${packs.path}/${pack.file}').copySync('${release.path}/${pack.file}');
  }
  manifestFile.copySync('${release.path}/manifest.json');
  signatureFile.copySync('${release.path}/manifest.sig');
  commands.add(
    'gh release create $tag release/$tag/* --repo $repository '
    "--title 'Pathwise catalogue ${manifest.catalogueVersion}' "
    "--notes 'Signed catalogue version ${manifest.catalogueVersion}, "
    "${manifest.totalLevels} levels.'",
  );

  commands.add('(cd npm/$manifestPackage && npm publish --access public)');

  final script = StringBuffer()
    ..writeln('#!/bin/sh')
    ..writeln(
      '# Generated by validate_catalogue publish-prepare. Read it, then run it',
    )
    ..writeln('# from this directory. Publish the packs first and the manifest')
    ..writeln('# last: the manifest is what tells apps the packs exist.')
    ..writeln('set -eu')
    ..writeln('cd "\$(dirname "\$0")"');
  // Separate explicit steps so the discovery manifest cannot be published
  // by falling through from the legacy batch before pack releases are ready.
  script.writeln(r'case "${1:-}" in');
  script.writeln('  packs)');
  for (final command in commands.take(commands.length - 2)) {
    script.writeln('    $command');
  }
  script
    ..writeln('    ;;')
    ..writeln('  legacy) ${commands[commands.length - 2]} ;;')
    ..writeln('  manifest) ${commands.last} ;;')
    ..writeln(
      '  *) echo "Run packs, publish individual releases, run legacy, promote and audit production, then run manifest." >&2; exit 2 ;;',
    )
    ..writeln('esac');
  File('${out.path}/publish.sh').writeAsStringSync(script.toString());
  return PublishPlan(directory: out, commands: commands);
}

void _writePackage(
  Directory dir, {
  required String name,
  required String version,
  required String description,
  File? license,
  List<String> files = const ['packs', 'README.md'],
}) {
  final hasLicense = license != null && license.existsSync();
  final package = {
    'name': name,
    'version': version,
    'description': description,
    'files': [...files, if (hasLicense) 'LICENSE.txt'],
    'license': hasLicense ? 'SEE LICENSE IN LICENSE.txt' : 'UNLICENSED',
    'publishConfig': {'access': 'public'},
  };
  File('${dir.path}/package.json')
      .writeAsStringSync('${_encoder.convert(package)}\n');
  File('${dir.path}/README.md').writeAsStringSync(
    '# $name\n\n$description\n\nPublished versions of this package never '
    'change. The files are binary and checked by the Pathwise app against a '
    'signed manifest; they are not meant to be used any other way.\n',
  );
  if (hasLicense) license.copySync('${dir.path}/LICENSE.txt');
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
    if (name.startsWith('pack-') && name.endsWith('.pwc')) file.deleteSync();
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
