import 'dart:convert';
import 'dart:typed_data';

/// Raised for any pack, record or manifest that cannot be trusted. Callers
/// treat it as "this file is bad", never as a bug to retry.
class CatalogueFormatException implements Exception {
  const CatalogueFormatException(this.message);
  final String message;

  @override
  String toString() => 'CatalogueFormatException: $message';
}

/// A well-formed file that this build of the app cannot read: a newer format,
/// or gameplay rules it does not implement. Updating the app fixes it.
final class UnsupportedCatalogueException extends CatalogueFormatException {
  const UnsupportedCatalogueException(super.message);
}

/// Writes unsigned integers of up to 32 bits, least significant bit first.
final class BitWriter {
  final List<int> _bytes = [];
  int _accumulator = 0;
  int _filled = 0;

  int get bitLength => _bytes.length * 8 + _filled;

  void write(int value, int width) {
    if (width < 0 || width > 32) throw RangeError.value(width, 'width');
    if (value < 0 || (width < 32 && value >= (1 << width))) {
      throw RangeError.value(value, 'value', 'does not fit in $width bits');
    }
    _accumulator |= value << _filled;
    _filled += width;
    while (_filled >= 8) {
      _bytes.add(_accumulator & 0xFF);
      _accumulator >>= 8;
      _filled -= 8;
    }
  }

  void writeFlag(bool value) => write(value ? 1 : 0, 1);

  /// The bytes written so far, with the last partial byte zero-padded.
  Uint8List takeBytes() {
    final out = [..._bytes, if (_filled > 0) _accumulator & 0xFF];
    return Uint8List.fromList(out);
  }
}

/// Reads what [BitWriter] wrote. Reading past the end throws a
/// [CatalogueFormatException] instead of returning zeros.
final class BitReader {
  BitReader(this._bytes, [this._limit]);

  final Uint8List _bytes;
  final int? _limit;
  int _position = 0;

  int get bitPosition => _position;

  int read(int width) {
    if (width < 0 || width > 32) throw RangeError.value(width, 'width');
    final end = (_limit ?? _bytes.length * 8);
    if (_position + width > end) {
      throw const CatalogueFormatException('Record is truncated');
    }
    var value = 0;
    var got = 0;
    while (got < width) {
      final byte = _bytes[_position >> 3];
      final offset = _position & 7;
      final take = (8 - offset) < (width - got) ? 8 - offset : width - got;
      final bits = (byte >> offset) & ((1 << take) - 1);
      value |= bits << got;
      got += take;
      _position += take;
    }
    return value;
  }

  bool readFlag() => read(1) == 1;
}

/// Appends [value] as a LEB128 variable-length integer.
void writeVarint(List<int> out, int value) {
  if (value < 0) throw RangeError.value(value, 'value');
  var rest = value;
  while (rest >= 0x80) {
    out.add((rest & 0x7F) | 0x80);
    rest >>= 7;
  }
  out.add(rest);
}

/// Reads a LEB128 integer at [offset]. Returns the value and the offset after
/// it.
(int, int) readVarint(Uint8List bytes, int offset) {
  var value = 0;
  var shift = 0;
  var at = offset;
  while (true) {
    if (at >= bytes.length || shift > 28) {
      throw const CatalogueFormatException('Bad length prefix');
    }
    final byte = bytes[at++];
    value |= (byte & 0x7F) << shift;
    if (byte & 0x80 == 0) return (value, at);
    shift += 7;
  }
}

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

/// CRC-32 (IEEE). Detects accidental damage; authenticity comes from SHA-256
/// and the signed manifest.
int crc32(List<int> bytes, [int start = 0, int? end]) {
  var crc = 0xFFFFFFFF;
  final stop = end ?? bytes.length;
  for (var i = start; i < stop; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// 64-bit FNV-1a. Dart integers are 64-bit on the VM, so the product wraps.
int fnv64(List<int> bytes, [int seed = 0xcbf29ce484222325]) {
  var hash = seed;
  for (final byte in bytes) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return hash;
}

int hashText(String text) => fnv64(utf8.encode(text));

String hex64(int value) => value.toRadixString(16).padLeft(16, '0');

String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List bytesOfHex(String hex) {
  if (hex.length.isOdd) {
    throw const CatalogueFormatException('Odd-length hex string');
  }
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final value = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    if (value == null) {
      throw const CatalogueFormatException('Invalid hex string');
    }
    out[i] = value;
  }
  return out;
}

int readU16(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes).getUint16(at, Endian.little);

int readU32(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes).getUint32(at, Endian.little);

int readU64(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes).getUint64(at, Endian.little);

void putU16(Uint8List bytes, int at, int value) =>
    ByteData.sublistView(bytes).setUint16(at, value, Endian.little);

void putU32(Uint8List bytes, int at, int value) =>
    ByteData.sublistView(bytes).setUint32(at, value, Endian.little);

void putU64(Uint8List bytes, int at, int value) =>
    ByteData.sublistView(bytes).setUint64(at, value, Endian.little);
