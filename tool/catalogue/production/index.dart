import 'dart:typed_data';

/// A hash set from board fingerprints to level numbers, in two typed arrays.
///
/// A million entries take about 24 MB with load factor 0.5, and nothing is
/// allocated per entry. The same fingerprint may be stored more than once, so
/// a genuine 64-bit collision between two different boards is kept apart: the
/// caller checks every level [lookup] returns against the real boards.
final class FingerprintIndex {
  FingerprintIndex({int capacity = 1024}) {
    var size = 1024;
    while (size < capacity) {
      size <<= 1;
    }
    _keys = Int64List(size);
    _levels = Int32List(size);
  }

  late Int64List _keys;
  late Int32List _levels;
  int _count = 0;

  int get length => _count;

  /// Level 0 marks an empty slot, so a stored key of 0 is remapped. Levels
  /// start at 1.
  static int _key(int hash) => hash == 0 ? 1 : hash;

  static int _slot(int key, int mask) {
    var h = key ^ (key >>> 33);
    h *= 0x62A9D9ED799705F5;
    h ^= h >>> 28;
    return h & mask;
  }

  /// Adds [level] under [hash].
  void add(int hash, int level) {
    if ((_count + 1) * 2 > _keys.length) _grow();
    _insert(_key(hash), level);
    _count++;
  }

  void _insert(int key, int level) {
    final mask = _keys.length - 1;
    var slot = _slot(key, mask);
    while (_levels[slot] != 0) {
      slot = (slot + 1) & mask;
    }
    _keys[slot] = key;
    _levels[slot] = level;
  }

  /// Every level stored under [hash].
  List<int> lookup(int hash) {
    final key = _key(hash);
    final mask = _keys.length - 1;
    var slot = _slot(key, mask);
    List<int>? found;
    while (_levels[slot] != 0) {
      if (_keys[slot] == key) (found ??= []).add(_levels[slot]);
      slot = (slot + 1) & mask;
    }
    return found ?? const [];
  }

  void _grow() {
    final oldKeys = _keys;
    final oldLevels = _levels;
    _keys = Int64List(oldKeys.length * 2);
    _levels = Int32List(oldKeys.length * 2);
    for (var i = 0; i < oldKeys.length; i++) {
      if (oldLevels[i] != 0) _insert(oldKeys[i], oldLevels[i]);
    }
  }
}

/// File offsets of accepted levels, by level number, without a hash map.
final class OffsetTable {
  Int64List _offsets = Int64List(1024)..fillRange(0, 1024, -1);

  void set(int level, int offset) {
    if (level >= _offsets.length) {
      var size = _offsets.length;
      while (size <= level) {
        size *= 2;
      }
      final grown = Int64List(size)..fillRange(0, size, -1);
      grown.setRange(0, _offsets.length, _offsets);
      _offsets = grown;
    }
    _offsets[level] = offset;
  }

  /// The offset of [level], or -1.
  int operator [](int level) =>
      level >= 0 && level < _offsets.length ? _offsets[level] : -1;

  bool has(int level) => this[level] >= 0;
}
