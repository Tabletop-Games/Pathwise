import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Immutable once a snapshot references it. The JSON root contains only the
/// digest. One active page per stream stays inline for frequent writes.
final class SavePage {
  SavePage(this.bytes);
  final Uint8List bytes;
  late final String hash = sha256.convert(bytes).toString();
  String toJson() => hash;
}

const pagedSchema = 17;
const pagesKey = 'campaignPages';

Map<String, dynamic> pagesOf(Map<String, dynamic> payload) {
  final pages = payload[pagesKey];
  if (pages == null && payload['schemaVersion'] != pagedSchema) return {};
  if (payload['schemaVersion'] != pagedSchema ||
      pages is! Map<String, dynamic> ||
      pages.length > 8192) {
    throw const FormatException('Invalid campaign index');
  }
  return pages;
}

Future<void> hydratePages(
  Map<String, dynamic> payload,
  Future<Uint8List> Function(String) read,
) async {
  final pages = pagesOf(payload);
  if (payload['schemaVersion'] == pagedSchema) {
    final active = payload['activePages'];
    if (active is! Map<String, dynamic> || active.length > 3)
      throw const FormatException('Invalid active pages');
    final pattern = RegExp(r'^(runs|credits|extended)/(0|[1-9][0-9]{0,4})$');
    for (final key in [...pages.keys, ...active.keys]) {
      if (!pattern.hasMatch(key) ||
          pages.containsKey(key) && active.containsKey(key))
        throw const FormatException('Invalid page address');
    }
  }
  for (final key in pages.keys.toList()) {
    final hash = pages[key];
    if (hash is SavePage) continue;
    if (hash is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('Invalid save page digest');
    }
    final page = SavePage(await read(hash));
    if (page.hash != hash) throw const FormatException('Damaged save page');
    pages[key] = page;
  }
}

/// Fixed-size pages support sparse level numbers and O(1) lookups.
/// A frozen page is copied only on its next mutation.
class PageTable {
  PageTable(this.prefix, this.size);
  final String prefix;
  final int size;
  final _frozen = <int, SavePage>{};
  final _dirty = <int, Uint8List>{};
  int? _active;
  String? _inline;

  Uint8List? read(int index) => _dirty[index] ?? _frozen[index]?.bytes;
  Uint8List edit(int index) {
    _active = index;
    _inline = null;
    return _dirty.putIfAbsent(index, () {
      final old = _frozen.remove(index);
      return old == null ? Uint8List(size) : Uint8List.fromList(old.bytes);
    });
  }

  void _freeze() {
    for (final entry in _dirty.entries) {
      _frozen[entry.key] = SavePage(entry.value);
    }
    _dirty.clear();
  }

  PageTable copy() {
    _freeze();
    return PageTable(prefix, size)
      .._active = _active
      .._inline = _inline
      .._frozen.addAll(_frozen);
  }

  Iterable<MapEntry<int, SavePage>> get entries {
    _freeze();
    return _frozen.entries;
  }

  bool get isEmpty => _dirty.isEmpty && _frozen.isEmpty;

  String _encode(SavePage page) {
    var end = page.bytes.length;
    while (end > 0 && page.bytes[end - 1] == 0) {
      end--;
    }
    final bytes = Uint8List.sublistView(page.bytes, 0, end);
    return '${sha256.convert(bytes)}:${base64Encode(bytes)}';
  }

  void write(Map<String, dynamic> pages, Map<String, String> active) {
    _freeze();
    for (final e in _frozen.entries) {
      final key = '$prefix/${e.key}';
      if (e.key == _active) {
        active[key] = _inline ??= _encode(e.value);
      } else {
        pages[key] = e.value;
      }
    }
  }

  void load(Map<String, dynamic> pages, Map<String, dynamic> active) {
    void add(String key, SavePage page) {
      final index = int.tryParse(key.substring(prefix.length + 1));
      if (index == null ||
          index < 0 ||
          index > 100000 ||
          _frozen.containsKey(index) ||
          page.bytes.length != size) {
        throw const FormatException('Invalid campaign page');
      }
      _frozen[index] = page;
    }

    for (final e in pages.entries) {
      if (e.key.startsWith('$prefix/')) add(e.key, e.value as SavePage);
    }
    for (final e in active.entries) {
      if (!e.key.startsWith('$prefix/')) continue;
      if (_active != null) throw const FormatException('Repeated active page');
      _inline = e.value as String;
      final parts = _inline!.split(':');
      if (parts.length != 2) throw const FormatException('Invalid inline page');
      final bytes = base64Decode(parts.last);
      if (bytes.length > size ||
          sha256.convert(bytes).toString() != parts.first)
        throw const FormatException('Damaged inline page');
      add(e.key, SavePage(Uint8List(size)..setAll(0, bytes)));
      _active = int.parse(e.key.substring(prefix.length + 1));
    }
  }
}
