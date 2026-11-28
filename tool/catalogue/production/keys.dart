import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/ed25519.dart';
import 'package:pathwise/catalogue/manifest.dart';

/// Creates an Ed25519 signing key in [dir]: `signing.key` (the 32-byte secret
/// seed as hex, readable only by its owner) and `signing.pub` (the public key
/// and its id, safe to share and to commit).
///
/// Refuses to overwrite an existing key. Keep `signing.key` off the
/// repository and back it up: without it no one can extend the catalogue, and
/// anyone who has it can publish one the app will trust.
TrustedKey generateSigningKey(Directory dir, String keyId, {Random? random}) {
  final key = File('${dir.path}/signing.key');
  final pub = File('${dir.path}/signing.pub');
  if (key.existsSync() || pub.existsSync()) {
    throw StateError('A signing key already exists in ${dir.path}');
  }
  dir.createSync(recursive: true);
  final rng = random ?? Random.secure();
  final seed = Uint8List.fromList([
    for (var i = 0; i < 32; i++) rng.nextInt(256),
  ]);
  final publicKey = ed25519PublicKey(seed);
  key.writeAsStringSync('${hexOf(seed)}\n');
  if (!Platform.isWindows) Process.runSync('chmod', ['600', key.path]);
  pub.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({'keyId': keyId, 'publicKey': hexOf(publicKey)})}\n',
  );
  return TrustedKey(id: keyId, publicKey: publicKey);
}

/// The 32-byte seed stored in a `signing.key` file.
Uint8List readSigningSeed(File file) {
  final seed = bytesOfHex(file.readAsStringSync().trim());
  if (seed.length != 32) {
    throw const CatalogueFormatException('A signing key is 32 bytes of hex');
  }
  return seed;
}

/// The public key stored in a `signing.pub` file.
TrustedKey readPublicKey(File file) {
  final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  return TrustedKey.fromHex(
    json['keyId']! as String,
    json['publicKey']! as String,
  );
}

/// Signs `manifest.json` in [directory] with the key in [keyFile] and writes
/// `manifest.sig` beside it. The signature is checked against the derived
/// public key before it is written.
File signManifestFile(Directory directory, File keyFile, String keyId) {
  final manifest = File('${directory.path}/manifest.json').readAsBytesSync();
  Manifest.parse(manifest);
  final seed = readSigningSeed(keyFile);
  final signature = ed25519Sign(seed, manifest);
  if (!ed25519Verify(ed25519PublicKey(seed), manifest, signature)) {
    throw StateError('The new signature does not verify');
  }
  final out = File('${directory.path}/manifest.sig');
  out.writeAsBytesSync(encodeSignatureFile(keyId, signature));
  return out;
}
