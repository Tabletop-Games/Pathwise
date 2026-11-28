import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/catalogue/versions.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';

import '../support/catalogue_fixture.dart';

Uint8List build({int first = 101, int count = 150, int blockSize = 64}) {
  final builder = PackBuilder(
    packNumber: 2,
    firstLevel: first,
    catalogueVersion: 5,
    engine: 0x1122334455667788,
    development: true,
    blockSize: blockSize,
  );
  for (var i = 0; i < count; i++) {
    builder.add(sampleRecord(first + i));
  }
  return builder.build();
}

void main() {
  final bytes = build();
  final reader = PackReader.parse(bytes);

  test('the header says what the pack is', () {
    final h = reader.header;
    expect(h.packNumber, 2);
    expect(h.firstLevel, 101);
    expect(h.count, 150);
    expect(h.lastLevel, 250);
    expect(h.catalogueVersion, 5);
    expect(h.rulesVersion, gameplayRulesVersion);
    expect(h.formatVersion, catalogueFormatVersion);
    expect(h.development, isTrue);
    expect(h.engine, 0x1122334455667788);
    expect(h.blockSize, 64);
    expect(h.blockCount, 3);
    expect(h.length, bytes.length);
  });

  test('the same records always build the same bytes', () {
    expect(build(), bytes);
  });

  test('every level is reachable and is the level that was stored', () {
    for (var level = 101; level <= 250; level++) {
      expect(reader.recordFor(level), sampleRecord(level), reason: '$level');
    }
  });

  test('boundaries: first, last, block edges and outside', () {
    for (final level in [101, 164, 165, 228, 229, 250]) {
      expect(reader.levelAt(level).board.puzzle.size, greaterThan(1));
    }
    expect(() => reader.recordFor(100), throwsRangeError);
    expect(() => reader.recordFor(251), throwsRangeError);
  });

  test('a pack with one level, and with an exact block multiple', () {
    expect(PackReader.parse(build(count: 1)).levelAt(101), isNotNull);
    final exact = PackReader.parse(build(count: 128));
    expect(exact.header.blockCount, 2);
    expect(exact.recordFor(228), sampleRecord(228));
    expect(() => exact.recordFor(229), throwsRangeError);
  });

  test('blocks compress', () {
    final raw = [for (var l = 101; l <= 250; l++) sampleRecord(l).length]
        .reduce((a, b) => a + b);
    expect(bytes.length, lessThan(raw + 64 + 3 * 8));
  });

  test('decoding is fast enough to be instant', () {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      for (var level = 101; level <= 250; level++) {
        reader.levelAt(level);
      }
    }
    watch.stop();
    final perLevelMicros = watch.elapsedMicroseconds / (20 * 150);
    // Debug-mode JIT is slow; a whole millisecond is far above what a phone
    // needs and far below anything the player could notice.
    expect(perLevelMicros, lessThan(1000));
  });

  test('every level can be verified', () {
    reader.verifyBlocks();
    reader.verifyAll();
  });

  test('levels decode to distinct identities', () {
    final seen = <String>{};
    for (var level = 101; level <= 112; level++) {
      seen.add(canonicalBoard(reader.levelAt(level).board.puzzle));
    }
    expect(seen.length, greaterThan(1));
  });

  group('damaged packs are refused', () {
    void expectRefused(Uint8List damaged) {
      expect(() {
        PackReader.parse(damaged).verifyBlocks();
      }, throwsA(isA<CatalogueFormatException>()));
    }

    Uint8List patched(void Function(Uint8List) change, {bool crc = true}) {
      final copy = Uint8List.fromList(bytes);
      change(copy);
      if (crc) putU32(copy, 52, crc32(copy, 0, 52));
      return copy;
    }

    test('wrong magic', () => expectRefused(patched((b) => b[0] = 0x58)));

    test('flipped header byte without a matching CRC', () {
      expectRefused(patched((b) => b[9] ^= 1, crc: false));
    });

    test('truncated file', () {
      expectRefused(Uint8List.sublistView(bytes, 0, bytes.length - 10));
      expectRefused(Uint8List.sublistView(bytes, 0, 30));
      expectRefused(Uint8List(0));
    });

    test('extra bytes at the end', () {
      expectRefused(Uint8List.fromList([...bytes, 0]));
    });

    test('a damaged block', () {
      final damaged = Uint8List.fromList(bytes);
      damaged[bytes.length - 20] ^= 0x10;
      expectRefused(damaged);
    });

    test('a damaged index', () {
      expectRefused(patched((b) => putU32(b, 64 + 8, 0xFFFFFF)));
    });

    test('an inconsistent header', () {
      expectRefused(patched((b) => putU32(b, 28, 99)));
      expectRefused(patched((b) => putU32(b, 16, 0)));
    });

    test('an unsupported format version is distinguished', () {
      final future = patched((b) => putU16(b, 4, catalogueFormatVersion + 1));
      expect(
        () => PackReader.parse(future),
        throwsA(isA<UnsupportedCatalogueException>()),
      );
    });

    test('other gameplay rules are distinguished', () {
      final other = patched((b) => putU16(b, 6, gameplayRulesVersion + 1));
      expect(
        () => PackReader.parse(other),
        throwsA(isA<UnsupportedCatalogueException>()),
      );
    });
  });
}
