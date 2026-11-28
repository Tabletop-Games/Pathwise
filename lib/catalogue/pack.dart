import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'bytes.dart';
import 'record.dart';
import 'versions.dart';

const packHeaderSize = 64;
const defaultBlockSize = 64;
const _magic = [0x50, 0x57, 0x43, 0x50]; // "PWCP"
const _blockEntrySize = 8;
const developmentFlag = 1;

final _deflate = ZLibCodec(level: 9, raw: true);

/// The fixed 64-byte header at the start of a pack file.
///
/// ```
///  0 magic "PWCP"        4  u16 format version     6  u16 rules version
///  8 u32 pack number    12  u32 first level       16  u32 level count
/// 20 u32 catalogue ver  24  u16 flags (1 = development)
/// 26 u16 block size     28  u32 block count       32  u32 index offset
/// 36 u32 data offset    40  u32 data length       44  u64 engine id
/// 52 u32 CRC-32 of bytes 0..51                    56  reserved, zero
/// ```
///
/// After the header comes the block index (per block: u32 offset into the
/// data section and u32 CRC-32 of the stored block), then the data section.
/// A stored block starts with one method byte (0 raw, 1 raw deflate) followed
/// by the records, each as a varint length and its bytes.
final class PackHeader {
  const PackHeader({
    required this.formatVersion,
    required this.rulesVersion,
    required this.packNumber,
    required this.firstLevel,
    required this.count,
    required this.catalogueVersion,
    required this.development,
    required this.blockSize,
    required this.blockCount,
    required this.indexOffset,
    required this.dataOffset,
    required this.dataLength,
    required this.engine,
  });

  final int formatVersion;
  final int rulesVersion;
  final int packNumber;
  final int firstLevel;
  final int count;
  final int catalogueVersion;
  final bool development;
  final int blockSize;
  final int blockCount;
  final int indexOffset;
  final int dataOffset;
  final int dataLength;

  /// A 64-bit identity of the engine sources that produced the records.
  final int engine;

  int get lastLevel => firstLevel + count - 1;
  int get length => dataOffset + dataLength;

  bool contains(int level) => level >= firstLevel && level <= lastLevel;

  /// Reads and validates the header. Never reads past [bytes].
  factory PackHeader.parse(Uint8List bytes) {
    if (bytes.length < packHeaderSize) {
      throw const CatalogueFormatException('Pack is shorter than its header');
    }
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i]) {
        throw const CatalogueFormatException('Not a Pathwise pack');
      }
    }
    if (crc32(bytes, 0, 52) != readU32(bytes, 52)) {
      throw const CatalogueFormatException('Pack header is damaged');
    }
    final format = readU16(bytes, 4);
    if (format != catalogueFormatVersion) {
      throw UnsupportedCatalogueException(
        'Pack format $format is not supported (this app reads '
        '$catalogueFormatVersion)',
      );
    }
    final rules = readU16(bytes, 6);
    if (rules != gameplayRulesVersion) {
      throw UnsupportedCatalogueException(
        'Pack was certified for gameplay rules $rules '
        '(this app plays $gameplayRulesVersion)',
      );
    }
    final header = PackHeader(
      formatVersion: format,
      rulesVersion: rules,
      packNumber: readU32(bytes, 8),
      firstLevel: readU32(bytes, 12),
      count: readU32(bytes, 16),
      catalogueVersion: readU32(bytes, 20),
      development: readU16(bytes, 24) & developmentFlag != 0,
      blockSize: readU16(bytes, 26),
      blockCount: readU32(bytes, 28),
      indexOffset: readU32(bytes, 32),
      dataOffset: readU32(bytes, 36),
      dataLength: readU32(bytes, 40),
      engine: readU64(bytes, 44),
    );
    if (header.count == 0 ||
        header.blockSize == 0 ||
        header.firstLevel < 1 ||
        header.blockCount !=
            (header.count + header.blockSize - 1) ~/ header.blockSize ||
        header.indexOffset != packHeaderSize ||
        header.dataOffset !=
            packHeaderSize + header.blockCount * _blockEntrySize) {
      throw const CatalogueFormatException('Pack header is inconsistent');
    }
    return header;
  }

  Uint8List toBytes() {
    final bytes = Uint8List(packHeaderSize);
    bytes.setRange(0, 4, _magic);
    putU16(bytes, 4, formatVersion);
    putU16(bytes, 6, rulesVersion);
    putU32(bytes, 8, packNumber);
    putU32(bytes, 12, firstLevel);
    putU32(bytes, 16, count);
    putU32(bytes, 20, catalogueVersion);
    putU16(bytes, 24, development ? developmentFlag : 0);
    putU16(bytes, 26, blockSize);
    putU32(bytes, 28, blockCount);
    putU32(bytes, 32, indexOffset);
    putU32(bytes, 36, dataOffset);
    putU32(bytes, 40, dataLength);
    putU64(bytes, 44, engine);
    putU32(bytes, 52, crc32(bytes, 0, 52));
    return bytes;
  }
}

/// Builds one pack from records added in level order.
final class PackBuilder {
  PackBuilder({
    required this.packNumber,
    required this.firstLevel,
    required this.catalogueVersion,
    required this.engine,
    this.development = false,
    this.blockSize = defaultBlockSize,
  });

  final int packNumber;
  final int firstLevel;
  final int catalogueVersion;
  final int engine;
  final bool development;
  final int blockSize;

  final List<Uint8List> _records = [];

  int get count => _records.length;

  /// Adds the record for the next level.
  void add(Uint8List record) {
    if (record.isEmpty) throw ArgumentError('Empty record');
    _records.add(record);
  }

  /// The complete pack file. The same records always give the same bytes.
  Uint8List build() {
    if (_records.isEmpty) throw StateError('A pack needs at least one level');
    final blockCount = (_records.length + blockSize - 1) ~/ blockSize;
    final stored = <Uint8List>[];
    for (var b = 0; b < blockCount; b++) {
      final payload = <int>[];
      final end = (b + 1) * blockSize < _records.length
          ? (b + 1) * blockSize
          : _records.length;
      for (var i = b * blockSize; i < end; i++) {
        writeVarint(payload, _records[i].length);
        payload.addAll(_records[i]);
      }
      final packed = _deflate.encode(payload);
      final useDeflate = packed.length < payload.length;
      final body = useDeflate ? packed : payload;
      stored.add(Uint8List.fromList([useDeflate ? 1 : 0, ...body]));
    }
    final dataLength = stored.fold<int>(0, (sum, b) => sum + b.length);
    final header = PackHeader(
      formatVersion: catalogueFormatVersion,
      rulesVersion: gameplayRulesVersion,
      packNumber: packNumber,
      firstLevel: firstLevel,
      count: _records.length,
      catalogueVersion: catalogueVersion,
      development: development,
      blockSize: blockSize,
      blockCount: blockCount,
      indexOffset: packHeaderSize,
      dataOffset: packHeaderSize + blockCount * _blockEntrySize,
      dataLength: dataLength,
      engine: engine,
    );
    final out = Uint8List(header.length);
    out.setRange(0, packHeaderSize, header.toBytes());
    var offset = 0;
    for (var b = 0; b < blockCount; b++) {
      final entry = packHeaderSize + b * _blockEntrySize;
      putU32(out, entry, offset);
      putU32(out, entry + 4, crc32(stored[b]));
      out.setRange(
        header.dataOffset + offset,
        header.dataOffset + offset + stored[b].length,
        stored[b],
      );
      offset += stored[b].length;
    }
    return out;
  }
}

/// Random access to the levels of one pack held in memory.
///
/// A pack is a few hundred kilobytes, so the whole file is kept. Only the few
/// blocks being played are inflated, and a small cache keeps the last ones.
final class PackReader {
  PackReader._(this.bytes, this.header, {int cacheBlocks = 8})
    : _cacheLimit = cacheBlocks;

  /// Validates the header and the layout of [bytes]. Block contents are
  /// checked when they are first read, or all at once by [verifyAll].
  factory PackReader.parse(Uint8List bytes, {int cacheBlocks = 8}) {
    final header = PackHeader.parse(bytes);
    if (bytes.length != header.length) {
      throw const CatalogueFormatException('Pack length does not match');
    }
    var previous = -1;
    for (var b = 0; b < header.blockCount; b++) {
      final offset = readU32(bytes, header.indexOffset + b * _blockEntrySize);
      final first = b == 0 && offset != 0;
      if (first || offset <= previous || offset >= header.dataLength) {
        throw const CatalogueFormatException('Block index is damaged');
      }
      previous = offset;
    }
    return PackReader._(bytes, header, cacheBlocks: cacheBlocks);
  }

  final Uint8List bytes;
  final PackHeader header;
  final int _cacheLimit;
  final LinkedHashMap<int, List<Uint8List>> _cache = LinkedHashMap();

  bool contains(int level) => header.contains(level);

  int _blockOffset(int block) =>
      readU32(bytes, header.indexOffset + block * _blockEntrySize);

  List<Uint8List> _block(int block) {
    final cached = _cache.remove(block);
    if (cached != null) {
      _cache[block] = cached;
      return cached;
    }
    final start = header.dataOffset + _blockOffset(block);
    final end = block + 1 < header.blockCount
        ? header.dataOffset + _blockOffset(block + 1)
        : header.length;
    final stored = Uint8List.sublistView(bytes, start, end);
    final crc = readU32(
      bytes,
      header.indexOffset + block * _blockEntrySize + 4,
    );
    if (stored.isEmpty || crc32(stored) != crc) {
      throw CatalogueFormatException('Block $block is damaged');
    }
    final List<int> payload;
    if (stored[0] == 0) {
      payload = Uint8List.sublistView(stored, 1);
    } else if (stored[0] == 1) {
      try {
        payload = _deflate.decode(Uint8List.sublistView(stored, 1));
      } on Object {
        throw CatalogueFormatException('Block $block cannot be inflated');
      }
    } else {
      throw UnsupportedCatalogueException('Unknown block method ${stored[0]}');
    }
    final data = payload is Uint8List ? payload : Uint8List.fromList(payload);
    final expected = block + 1 < header.blockCount
        ? header.blockSize
        : header.count - block * header.blockSize;
    final records = <Uint8List>[];
    var at = 0;
    for (var i = 0; i < expected; i++) {
      final (length, next) = readVarint(data, at);
      if (length == 0 || next + length > data.length) {
        throw CatalogueFormatException('Block $block is truncated');
      }
      records.add(Uint8List.sublistView(data, next, next + length));
      at = next + length;
    }
    if (at != data.length) {
      throw CatalogueFormatException('Block $block has trailing data');
    }
    _cache[block] = records;
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
    return records;
  }

  /// How many blocks are stored deflated. The rest are stored raw because
  /// deflating them would not make them smaller.
  int get deflatedBlocks {
    var count = 0;
    for (var b = 0; b < header.blockCount; b++) {
      if (bytes[header.dataOffset + _blockOffset(b)] == 1) count++;
    }
    return count;
  }

  /// The raw record of [level].
  Uint8List recordFor(int level) {
    if (!contains(level)) {
      throw RangeError.range(level, header.firstLevel, header.lastLevel);
    }
    final index = level - header.firstLevel;
    return _block(index ~/ header.blockSize)[index % header.blockSize];
  }

  /// Decodes and checks [level].
  DecodedLevel levelAt(int level) => decodeLevel(recordFor(level));

  /// Reads every block and checks its CRC. Cheaper than decoding.
  void verifyBlocks() {
    for (var b = 0; b < header.blockCount; b++) {
      _block(b);
    }
    _cache.clear();
  }

  /// Decodes every level, replaying each stored route through the game's
  /// rules. Used by tools and tests.
  void verifyAll() {
    for (var level = header.firstLevel; level <= header.lastLevel; level++) {
      levelAt(level);
    }
    _cache.clear();
  }
}
