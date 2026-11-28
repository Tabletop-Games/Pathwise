import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/ed25519.dart';

void main() {
  // RFC 8032, section 7.1.
  const vectors = [
    (
      'TEST 1',
      '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60',
      'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a',
      '',
      'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
    ),
    (
      'TEST 2',
      '4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb',
      '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c',
      '72',
      '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00',
    ),
  ];

  for (final (name, secret, public, message, signature) in vectors) {
    test('RFC 8032 $name', () {
      final seed = bytesOfHex(secret);
      final data = bytesOfHex(message);
      expect(hexOf(ed25519PublicKey(seed)), public);
      expect(hexOf(ed25519Sign(seed, data)), signature);
      expect(
        ed25519Verify(bytesOfHex(public), data, bytesOfHex(signature)),
        isTrue,
      );
    });
  }

  group('verification', () {
    final seed = Uint8List.fromList(List.generate(32, (i) => i));
    final publicKey = ed25519PublicKey(seed);
    final message = Uint8List.fromList(List.generate(300, (i) => i % 251));
    final signature = ed25519Sign(seed, message);

    test('a signature verifies', () {
      expect(ed25519Verify(publicKey, message, signature), isTrue);
    });

    test('a changed message does not', () {
      final other = Uint8List.fromList(message)..[10] ^= 1;
      expect(ed25519Verify(publicKey, other, signature), isFalse);
    });

    test('a changed signature does not', () {
      for (final index in [0, 31, 32, 63]) {
        final other = Uint8List.fromList(signature)..[index] ^= 1;
        expect(
          ed25519Verify(publicKey, message, other),
          isFalse,
          reason: '$index',
        );
      }
    });

    test('another key does not', () {
      final other = ed25519PublicKey(Uint8List(32)..[0] = 9);
      expect(ed25519Verify(other, message, signature), isFalse);
    });

    test('malformed keys and signatures are false, not exceptions', () {
      expect(ed25519Verify(Uint8List(31), message, signature), isFalse);
      expect(ed25519Verify(publicKey, message, Uint8List(63)), isFalse);
      expect(
        ed25519Verify(
          Uint8List(32)..fillRange(0, 32, 0xFF),
          message,
          signature,
        ),
        isFalse,
      );
    });

    test('a signature with s outside the group order is refused', () {
      final malleated = Uint8List.fromList(signature);
      for (var i = 32; i < 64; i++) {
        malleated[i] = 0xFF;
      }
      expect(ed25519Verify(publicKey, message, malleated), isFalse);
    });
  });
}
