import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pathwise/catalogue/bytes.dart';

/// One accepted level as stored in `accepted.bin`.
final class AcceptedEntry {
  const AcceptedEntry({
    required this.level,
    required this.candidate,
    required this.engine,
    required this.milliseconds,
    required this.canonical,
    required this.record,
  });

  final int level;
  final int candidate;

  /// Index into the engines listed in `production.json`.
  final int engine;
  final int milliseconds;
  final int canonical;
  final Uint8List record;
}

const _fileMagic = [0x50, 0x57, 0x41, 0x4C]; // "PWAL"
const _fileHeader = 8;
const _marker = 0xA5;
const _entryFixed = 1 + 4 + 2 + 1 + 4 + 8 + 2;

/// The append-only log of accepted levels.
///
/// ```
/// file   "PWAL" u16 version u16 0
/// entry  0xA5 u32 level u16 candidate u8 engine u32 ms u64 canonical
///        u16 record length, the record, u32 CRC-32 of everything before it
/// ```
///
/// Each entry is complete and checksummed. A crash can leave one torn entry at
/// the end; [open] drops it and carries on. Accepted levels are never
/// rewritten.
final class AcceptedLog {
  AcceptedLog._(this.file, this._out);

  final File file;
  final RandomAccessFile _out;
  int _pending = 0;

  /// Opens or creates the log. [onEntry] receives every intact entry in file
  /// order with the offset it starts at. A torn tail is truncated.
  static AcceptedLog open(
    File file, {
    void Function(AcceptedEntry entry, int offset)? onEntry,
  }) {
    if (!file.existsSync() || file.lengthSync() == 0) {
      file.parent.createSync(recursive: true);
      final header = Uint8List(_fileHeader)..setRange(0, 4, _fileMagic);
      putU16(header, 4, 1);
      file.writeAsBytesSync(header);
    }
    final reader = file.openSync();
    var good = _fileHeader;
    try {
      final head = reader.readSync(_fileHeader);
      if (head.length < _fileHeader ||
          [for (var i = 0; i < 4; i++) head[i]].join() != _fileMagic.join() ||
          readU16(Uint8List.fromList(head), 4) != 1) {
        throw const CatalogueFormatException('Not an accepted-levels log');
      }
      final length = reader.lengthSync();
      var offset = _fileHeader;
      while (offset + _entryFixed + 4 <= length) {
        reader.setPositionSync(offset);
        final fixed = reader.readSync(_entryFixed);
        if (fixed.length < _entryFixed || fixed[0] != _marker) break;
        final bytes = Uint8List.fromList(fixed);
        final recordLength = readU16(bytes, _entryFixed - 2);
        final total = _entryFixed + recordLength + 4;
        if (recordLength == 0 || offset + total > length) break;
        final rest = reader.readSync(recordLength + 4);
        if (rest.length < recordLength + 4) break;
        final whole = Uint8List(total)
          ..setRange(0, _entryFixed, fixed)
          ..setRange(_entryFixed, total, rest);
        if (crc32(whole, 0, total - 4) != readU32(whole, total - 4)) break;
        onEntry?.call(
          AcceptedEntry(
            level: readU32(whole, 1),
            candidate: readU16(whole, 5),
            engine: whole[7],
            milliseconds: readU32(whole, 8),
            canonical: readU64(whole, 12),
            record: Uint8List.sublistView(
              whole,
              _entryFixed,
              _entryFixed + recordLength,
            ),
          ),
          offset,
        );
        offset += total;
        good = offset;
      }
    } finally {
      reader.closeSync();
    }
    final out = file.openSync(mode: FileMode.append);
    if (out.lengthSync() != good) out.truncateSync(good);
    out.setPositionSync(good);
    return AcceptedLog._(file, out);
  }

  /// Appends [entry] and returns the offset it starts at.
  int append(AcceptedEntry entry) {
    final total = _entryFixed + entry.record.length + 4;
    final bytes = Uint8List(total);
    bytes[0] = _marker;
    putU32(bytes, 1, entry.level);
    putU16(bytes, 5, entry.candidate);
    bytes[7] = entry.engine;
    putU32(bytes, 8, entry.milliseconds.clamp(0, 0xFFFFFFFF));
    putU64(bytes, 12, entry.canonical);
    putU16(bytes, 20, entry.record.length);
    bytes.setRange(
      _entryFixed,
      _entryFixed + entry.record.length,
      entry.record,
    );
    putU32(bytes, total - 4, crc32(bytes, 0, total - 4));
    final offset = _out.positionSync();
    _out.writeFromSync(bytes);
    _pending++;
    if (_pending >= 64) flush();
    return offset;
  }

  /// Pushes buffered entries to disk.
  void flush() {
    if (_pending == 0) return;
    _out.flushSync();
    _pending = 0;
  }

  void close() {
    flush();
    _out.closeSync();
  }

  /// Reads the entry that starts at [offset].
  static AcceptedEntry read(RandomAccessFile reader, int offset) {
    reader.setPositionSync(offset);
    final fixed = Uint8List.fromList(reader.readSync(_entryFixed));
    final recordLength = readU16(fixed, _entryFixed - 2);
    final rest = Uint8List.fromList(reader.readSync(recordLength + 4));
    final whole = Uint8List(_entryFixed + recordLength + 4)
      ..setRange(0, _entryFixed, fixed)
      ..setRange(_entryFixed, _entryFixed + recordLength + 4, rest);
    final total = whole.length;
    if (fixed[0] != _marker ||
        crc32(whole, 0, total - 4) != readU32(whole, total - 4)) {
      throw const CatalogueFormatException('Accepted log entry is damaged');
    }
    return AcceptedEntry(
      level: readU32(whole, 1),
      candidate: readU16(whole, 5),
      engine: whole[7],
      milliseconds: readU32(whole, 8),
      canonical: readU64(whole, 12),
      record: Uint8List.sublistView(
        whole,
        _entryFixed,
        _entryFixed + recordLength,
      ),
    );
  }
}

/// A level that used its whole candidate budget without an acceptable board.
final class UnresolvedLevel {
  const UnresolvedLevel({
    required this.level,
    required this.candidates,
    required this.reasons,
  });

  final int level;

  /// How many candidates have been tried, numbered from 0.
  final int candidates;

  /// Rejection reason → count over those candidates.
  final Map<String, int> reasons;

  Map<String, Object?> toJson() => {
    'level': level,
    'candidates': candidates,
    'reasons': reasons,
  };

  factory UnresolvedLevel.fromJson(Map<String, Object?> json) =>
      UnresolvedLevel(
        level: json['level']! as int,
        candidates: json['candidates']! as int,
        reasons: Map<String, int>.from(json['reasons']! as Map),
      );
}

/// Appends and reads `unresolved.jsonl`. Later lines for a level replace
/// earlier ones; an accepted level is no longer unresolved.
final class UnresolvedLog {
  UnresolvedLog(this.file);

  final File file;

  Map<int, UnresolvedLevel> read() {
    final out = <int, UnresolvedLevel>{};
    if (!file.existsSync()) return out;
    for (final line in file.readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      try {
        final entry = UnresolvedLevel.fromJson(
          jsonDecode(line) as Map<String, Object?>,
        );
        out[entry.level] = entry;
      } on Object {
        // A torn last line from a crash; the level will be tried again.
      }
    }
    return out;
  }

  void append(UnresolvedLevel entry) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${jsonEncode(entry.toJson())}\n',
      mode: FileMode.append,
      flush: true,
    );
  }
}
