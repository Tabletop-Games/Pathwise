import 'dart:convert';
import 'dart:typed_data';

import '../persistence/save_pages.dart';
import 'game_state.dart';

/// One 32-bit little-endian word per level. Zero means unsolved.
/// The low 24 bits hold milliseconds + 1. Exception records preserve longer
/// runs and unusually large hint counts without rounding or saturation.
class CampaignHistory {
  static const width = 32768;
  static const _mask = 0xffffff;
  final _table = PageTable('runs', width * 4);
  static const _extendedWidth = 2048;
  final _long = PageTable('extended', _extendedWidth * 16);

  (int, int) _extra(int level) {
    final bytes = _long.read((level - 1) ~/ _extendedWidth);
    if (bytes == null) throw const FormatException('Missing extended result');
    final data = ByteData.sublistView(bytes);
    final offset = (level - 1) % _extendedWidth * 16;
    final ms = data.getInt64(offset, Endian.little);
    final hints = data.getInt64(offset + 8, Endian.little);
    if (ms < 0 || hints < 0 || ms < _mask && hints <= 15)
      throw const FormatException('Invalid extended result');
    return (ms, hints);
  }

  int count = 0, unassisted = 0, highest = 0, elapsed = 0;
  final ratings = List.filled(4, 0);
  int? best;

  int _word(int level) {
    final index = level - 1;
    final page = _table.read(index ~/ width);
    return page == null
        ? 0
        : ByteData.sublistView(page)
              .getUint32(index % width * 4, Endian.little);
  }

  bool has(int level) => _word(level) != 0;
  int? stars(int level) {
    final word = _word(level);
    return word == 0 ? null : (word >> 28) & 3;
  }

  RunResult? get(int level) {
    final word = _word(level);
    if (word == 0) return null;
    final extra = word >> 31 != 0 ? _extra(level) : null;
    return (
      milliseconds: extra?.$1 ?? ((word & _mask) - 1),
      hints: extra?.$2 ?? ((word >> 24) & 15),
      unassisted: word & (1 << 30) != 0,
    );
  }

  void set(int level, RunResult? result, int stars) {
    if (level < 1 || level > 100000000 || stars < 0 || stars > 3)
      throw const FormatException('Invalid campaign result');
    final old = get(level);
    if (old != null) {
      count--;
      elapsed -= old.milliseconds;
      ratings[this.stars(level)!]--;
      if (old.unassisted) unassisted--;
    }

    int word = 0;
    if (result != null) {
      final extended = result.milliseconds >= _mask || result.hints > 15;
      if (extended) {
        final data = ByteData.sublistView(
          _long.edit((level - 1) ~/ _extendedWidth),
        );
        final offset = (level - 1) % _extendedWidth * 16;
        data.setInt64(offset, result.milliseconds, Endian.little);
        data.setInt64(offset + 8, result.hints, Endian.little);
      }
      word =
          (extended
              ? 1 << 31
              : result.milliseconds + 1 | (result.hints << 24)) |
          (stars << 28) |
          (result.unassisted ? 1 << 30 : 0);
      _add(level, word, result.milliseconds);
    }
    final index = level - 1;
    ByteData.sublistView(_table.edit(index ~/ width))
        .setUint32(index % width * 4, word, Endian.little);
    if (old != null &&
        (old.milliseconds == best &&
                (result == null || result.milliseconds > old.milliseconds) ||
            result == null && highest == level)) {
      _recount();
    }
  }

  void _add(int level, int word, int ms) {
    count++;
    elapsed += ms;
    if (level > highest) highest = level;
    if (best == null || ms < best!) best = ms;
    ratings[(word >> 28) & 3]++;
    if (word & (1 << 30) != 0) unassisted++;
  }

  void _recount() {
    count = unassisted = highest = elapsed = 0;
    ratings.fillRange(0, 4, 0);
    best = null;

    for (final page in _table.entries) {
      final data = ByteData.sublistView(page.value.bytes);
      for (int i = 0; i < width; i++) {
        final word = data.getUint32(i * 4, Endian.little);
        if (word == 0) continue;
        final level = page.key * width + i + 1;
        int ms = (word & _mask) - 1;
        if (word >> 31 != 0) {
          ms = _extra(level).$1;
        }
        if (ms < 0 || level > 100000000)
          throw const FormatException('Invalid level data');
        _add(level, word, ms);
      }
    }
  }

  void load(Map<String, dynamic> snapshot) {
    _table.load(
      pagesOf(snapshot),
      snapshot['activePages'] as Map<String, dynamic>,
    );
    _long.load(
      pagesOf(snapshot),
      snapshot['activePages'] as Map<String, dynamic>,
    );
    _recount();
    if (count != snapshot['campaignCount'])
      throw const FormatException('Incomplete campaign history');
  }

  Map<String, dynamic> save(PageTable rewards) {
    final pages = <String, dynamic>{};
    final active = <String, String>{};
    _table.write(pages, active);
    rewards.write(pages, active);
    _long.write(pages, active);
    return {
      'schemaVersion': pagedSchema,
      pagesKey: pages,
      'activePages': active,
      'campaignCount': count,
    };
  }
}

/// Compact sparse claims, including holes left by unclaimed chapter rewards.
class JourneyIds extends Iterable<int> {
  Uint8List _bytes = Uint8List(0);
  String? _encoded;
  int _count = 0;
  @override
  int get length => _count;
  @override
  bool get isEmpty => _count == 0;
  @override
  bool contains(Object? id) =>
      id is int &&
      id >= 0 &&
      id ~/ 8 < _bytes.length &&
      _bytes[id ~/ 8] & (1 << (id % 8)) != 0;
  void addAll(Iterable<int> ids) => ids.forEach(add);
  void add(int id) {
    if (id < 0 || id > 10000000)
      throw const FormatException('Invalid journey ID');
    if (contains(id)) return;
    if (id ~/ 8 >= _bytes.length)
      _bytes = Uint8List((id ~/ 8192 + 1) * 1024)..setAll(0, _bytes);
    _bytes[id ~/ 8] |= 1 << (id % 8);
    _count++;
    _encoded = null;
  }

  void remove(int id) {
    if (!contains(id)) return;
    _bytes[id ~/ 8] &= ~(1 << (id % 8));
    _count--;
    _encoded = null;
  }

  Iterable<int> _ids() sync* {
    for (int i = 0; i < _bytes.length; i++) {
      if (_bytes[i] == 0) continue;
      for (int j = 0; j < 8; j++) {
        if (_bytes[i] & (1 << j) != 0) yield i * 8 + j;
      }
    }
  }

  @override
  Iterator<int> get iterator => _ids().iterator;
  String get bits => _encoded ??= base64Encode(_bytes);
  void restore(Object? value) {
    if (value == null) return;
    _bytes = base64Decode(value as String);
    _count = _ids().length;
  }
}
