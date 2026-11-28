import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';

void main() {
  group('bit packing', () {
    test('values of every width round-trip', () {
      final writer = BitWriter();
      final values = <(int, int)>[
        (0, 1),
        (1, 1),
        (5, 3),
        (127, 7),
        (1000, 10),
        (0xFFFFF, 20),
        (0xFFFFFFFF, 32),
        (0, 32),
        (42, 6),
      ];
      for (final (value, width) in values) {
        writer.write(value, width);
      }
      final bytes = writer.takeBytes();
      final reader = BitReader(bytes);
      for (final (value, width) in values) {
        expect(reader.read(width), value, reason: 'width $width');
      }
    });

    test('a value that does not fit is refused', () {
      expect(() => BitWriter().write(8, 3), throwsRangeError);
      expect(() => BitWriter().write(-1, 3), throwsRangeError);
    });

    test('reading past the end throws instead of returning zeros', () {
      final reader = BitReader(Uint8List.fromList([0xFF]));
      reader.read(8);
      expect(() => reader.read(1), throwsA(isA<CatalogueFormatException>()));
    });

    test('length is the exact number of bits written', () {
      final writer = BitWriter()
        ..write(1, 3)
        ..write(2, 6);
      expect(writer.bitLength, 9);
      expect(writer.takeBytes().length, 2);
    });
  });

  group('varint', () {
    test('round-trips values around the byte boundaries', () {
      for (final value in [
        0,
        1,
        127,
        128,
        300,
        16383,
        16384,
        2097151,
        1 << 28,
      ]) {
        final out = <int>[];
        writeVarint(out, value);
        final (read, next) = readVarint(Uint8List.fromList(out), 0);
        expect(read, value);
        expect(next, out.length);
      }
    });

    test('a truncated or overlong prefix is refused', () {
      expect(
        () => readVarint(Uint8List.fromList([0x80]), 0),
        throwsA(isA<CatalogueFormatException>()),
      );
      expect(
        () => readVarint(
          Uint8List.fromList([0x80, 0x80, 0x80, 0x80, 0x80, 0x01]),
          0,
        ),
        throwsA(isA<CatalogueFormatException>()),
      );
    });
  });

  group('checksums and hex', () {
    test('CRC-32 matches the standard check value', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    });

    test('hex round-trips and rejects bad input', () {
      final bytes = Uint8List.fromList([0, 1, 254, 255]);
      expect(hexOf(bytes), '0001feff');
      expect(bytesOfHex('0001feff'), bytes);
      expect(() => bytesOfHex('abc'), throwsA(isA<CatalogueFormatException>()));
      expect(() => bytesOfHex('zz'), throwsA(isA<CatalogueFormatException>()));
    });

    test('fixed-width integers are little-endian and round-trip', () {
      final bytes = Uint8List(16);
      putU16(bytes, 0, 0xABCD);
      putU32(bytes, 2, 0xDEADBEEF);
      putU64(bytes, 6, 0x0123456789ABCDEF);
      expect(bytes[0], 0xCD);
      expect(readU16(bytes, 0), 0xABCD);
      expect(readU32(bytes, 2), 0xDEADBEEF);
      expect(readU64(bytes, 6), 0x0123456789ABCDEF);
    });
  });
}
