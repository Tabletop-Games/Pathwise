import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'bytes.dart';
import 'ed25519.dart';
import 'versions.dart';

/// Dedicated mirror release. Signed batch tags remain valid on legacy mirrors.
String packReleaseTag(int number) =>
    'pack-${number.toString().padLeft(6, '0')}';

/// The file name of pack [number], such as `pack-000001.pwlp`.
String packFileName(int number) => '${packReleaseTag(number)}.pwlp';

/// The first level of pack [number] when every pack holds [packSize] levels.
int firstLevelOfPack(int number, int packSize) => (number - 1) * packSize + 1;

/// The pack that holds [level].
int packNumberFor(int level, int packSize) => (level - 1) ~/ packSize + 1;

/// SHA-256 of [bytes] as lowercase hex.
String sha256Hex(List<int> bytes) => hexOf(sha256.convert(bytes).bytes);

/// One pack in a manifest: what it holds, how to check it, and where the
/// immutable copy lives.
final class PackEntry {
  const PackEntry({
    required this.number,
    required this.firstLevel,
    required this.lastLevel,
    required this.bytes,
    required this.sha256,
    required this.since,
    required this.package,
    required this.version,
    required this.tag,
  });

  final int number;
  final int firstLevel;
  final int lastLevel;
  final int bytes;

  /// Lowercase hex SHA-256 of the whole pack file.
  final String sha256;

  /// The catalogue version in which this pack was first published. It is also
  /// written in the pack's own header.
  final int since;

  /// Legacy mirror identifiers retained in the signed v1 format. Build 16
  /// resolves releases by number and does not require a registry package.
  final String package;
  final String version;

  /// Legacy batch identifier, independent of the dedicated pack release.
  final String tag;

  int get count => lastLevel - firstLevel + 1;
  String get file => packFileName(number);

  bool contains(int level) => level >= firstLevel && level <= lastLevel;

  Map<String, Object?> toJson() => {
    'number': number,
    'first': firstLevel,
    'last': lastLevel,
    'bytes': bytes,
    'sha256': sha256,
    'since': since,
    'package': package,
    'version': version,
    'tag': tag,
  };

  factory PackEntry.fromJson(Object? json) {
    final m = _map(json, 'pack');
    return PackEntry(
      number: _int(m, 'number'),
      firstLevel: _int(m, 'first'),
      lastLevel: _int(m, 'last'),
      bytes: _int(m, 'bytes'),
      sha256: _string(m, 'sha256'),
      since: _int(m, 'since'),
      package: _string(m, 'package'),
      version: _string(m, 'version'),
      tag: _string(m, 'tag'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PackEntry &&
      other.number == number &&
      other.sha256 == sha256 &&
      other.bytes == bytes &&
      other.firstLevel == firstLevel &&
      other.lastLevel == lastLevel &&
      other.since == since &&
      other.package == package &&
      other.version == version &&
      other.tag == tag;

  @override
  int get hashCode => Object.hash(number, sha256);
}

/// The list of every published pack. It is data the app trusts only after
/// [verifyManifest] has checked its signature.
final class Manifest {
  Manifest({
    required this.catalogueVersion,
    required this.channel,
    required this.engine,
    required this.packSize,
    required Iterable<PackEntry> packs,
    this.formatVersion = catalogueFormatVersion,
    this.rulesVersion = gameplayRulesVersion,
  }) : packs = List.unmodifiable(packs) {
    _validate();
  }

  final int formatVersion;
  final int rulesVersion;

  /// Grows by one with every publication. The app never accepts a lower one
  /// than it has seen.
  final int catalogueVersion;

  /// `production` or `development`. Release builds accept only production.
  final String channel;

  /// Identity of the engine sources that produced the boards.
  final String engine;
  final int packSize;
  final List<PackEntry> packs;

  bool get isProduction => channel == 'production';
  int get totalLevels => packs.isEmpty ? 0 : packs.last.lastLevel;

  PackEntry? entryForLevel(int level) {
    if (level < 1 || packs.isEmpty || level > totalLevels) return null;
    final index = packNumberFor(level, packSize) - 1;
    return index < packs.length ? packs[index] : null;
  }

  PackEntry? entryNumbered(int number) =>
      number >= 1 && number <= packs.length ? packs[number - 1] : null;

  void _validate() {
    if (packSize < 1) throw const CatalogueFormatException('Bad pack size');
    if (channel != 'production' && channel != 'development') {
      throw CatalogueFormatException('Unknown channel "$channel"');
    }
    for (final (index, pack) in packs.indexed) {
      final expectedFirst = firstLevelOfPack(index + 1, packSize);
      if (pack.number != index + 1 ||
          pack.firstLevel != expectedFirst ||
          pack.lastLevel < pack.firstLevel ||
          pack.count > packSize ||
          (pack.count != packSize && index != packs.length - 1) ||
          pack.bytes <= packHeaderMinimum ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(pack.sha256)) {
        throw CatalogueFormatException(
          'Pack ${index + 1} does not fit the manifest layout',
        );
      }
    }
  }

  /// Serialised with a fixed key order, so equal manifests give equal bytes.
  Map<String, Object?> toJson() => {
    'format': formatVersion,
    'catalogueVersion': catalogueVersion,
    'rulesVersion': rulesVersion,
    'channel': channel,
    'engine': engine,
    'packSize': packSize,
    'totalLevels': totalLevels,
    'packs': [for (final pack in packs) pack.toJson()],
  };

  Uint8List toBytes() => Uint8List.fromList(
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(toJson())}\n'),
  );

  /// Parses manifest bytes. Does not check a signature.
  factory Manifest.parse(List<int> bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const CatalogueFormatException('Manifest is not valid JSON');
    }
    final m = _map(json, 'manifest');
    final format = _int(m, 'format');
    if (format != catalogueFormatVersion) {
      throw UnsupportedCatalogueException(
        'Manifest format $format is not supported',
      );
    }
    final rules = _int(m, 'rulesVersion');
    if (rules != gameplayRulesVersion) {
      throw UnsupportedCatalogueException(
        'Manifest needs gameplay rules $rules (this app plays '
        '$gameplayRulesVersion)',
      );
    }
    final packs = m['packs'];
    if (packs is! List) {
      throw const CatalogueFormatException('Manifest has no pack list');
    }
    final manifest = Manifest(
      catalogueVersion: _int(m, 'catalogueVersion'),
      channel: _string(m, 'channel'),
      engine: _string(m, 'engine'),
      packSize: _int(m, 'packSize'),
      packs: [for (final pack in packs) PackEntry.fromJson(pack)],
    );
    if (m['totalLevels'] != manifest.totalLevels) {
      throw const CatalogueFormatException('Manifest level count is wrong');
    }
    return manifest;
  }
}

/// Smaller than any real pack: the header alone is 64 bytes.
const packHeaderMinimum = 64;

Map<String, Object?> _map(Object? value, String what) {
  if (value is Map<String, Object?>) return value;
  throw CatalogueFormatException('Expected an object for $what');
}

int _int(Map<String, Object?> m, String key) {
  final value = m[key];
  if (value is int) return value;
  throw CatalogueFormatException('"$key" must be an integer');
}

String _string(Map<String, Object?> m, String key) {
  final value = m[key];
  if (value is String && value.isNotEmpty) return value;
  throw CatalogueFormatException('"$key" must be a non-empty string');
}

/// A public key the app trusts to sign manifests.
final class TrustedKey {
  const TrustedKey({required this.id, required this.publicKey});

  final String id;
  final Uint8List publicKey;

  factory TrustedKey.fromHex(String id, String hex) {
    final key = bytesOfHex(hex);
    if (key.length != 32) {
      throw const CatalogueFormatException('A public key is 32 bytes');
    }
    return TrustedKey(id: id, publicKey: key);
  }
}

/// A manifest whose signature has been verified.
final class SignedManifest {
  const SignedManifest({
    required this.manifest,
    required this.bytes,
    required this.signatureFile,
    required this.keyId,
  });

  final Manifest manifest;

  /// The manifest exactly as signed.
  final Uint8List bytes;

  /// The `manifest.sig` file exactly as received.
  final Uint8List signatureFile;
  final String keyId;
}

/// The `manifest.sig` file: which key signed the manifest bytes, and the
/// Ed25519 signature as hex.
Uint8List encodeSignatureFile(String keyId, List<int> signature) {
  final json = {
    'keyId': keyId,
    'algorithm': 'ed25519',
    'signature': hexOf(signature),
  };
  const encoder = JsonEncoder.withIndent('  ');
  return Uint8List.fromList(utf8.encode('${encoder.convert(json)}\n'));
}

/// Checks [signatureFile] against [manifestBytes] with one of [trusted], then
/// parses the manifest.
///
/// Throws [CatalogueFormatException] when the signature is missing, malformed,
/// made by an unknown key, or does not match the bytes.
SignedManifest verifyManifest(
  List<int> manifestBytes,
  List<int> signatureFile,
  Iterable<TrustedKey> trusted,
) {
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(signatureFile));
  } on FormatException {
    throw const CatalogueFormatException('Signature file is not valid JSON');
  }
  final m = _map(json, 'signature');
  if (m['algorithm'] != 'ed25519') {
    throw const CatalogueFormatException('Unsupported signature algorithm');
  }
  final keyId = _string(m, 'keyId');
  final signature = bytesOfHex(_string(m, 'signature'));
  TrustedKey? key;
  for (final candidate in trusted) {
    if (candidate.id == keyId) key = candidate;
  }
  if (key == null) {
    throw CatalogueFormatException('Manifest key "$keyId" is not trusted');
  }
  if (!ed25519Verify(key.publicKey, manifestBytes, signature)) {
    throw const CatalogueFormatException('Manifest signature is invalid');
  }
  return SignedManifest(
    manifest: Manifest.parse(manifestBytes),
    bytes: Uint8List.fromList(manifestBytes),
    signatureFile: Uint8List.fromList(signatureFile),
    keyId: keyId,
  );
}
