import 'dart:io';

import 'package:flutter/services.dart';

import 'save_pages.dart';

/// The root preference is the commit point. Never replace a referenced file
/// with different bytes or delete it before committing its replacement.
class PageFiles {
  PageFiles(this.name, {Directory? directory}) : _root = directory;
  final String name;
  Directory? _root;
  static const _channel = MethodChannel('com.shenmareparas.pathwise/storage');
  final _known = <String>{};

  Future<Directory> _directory() async {
    if (_root == null) {
      final path = await _channel.invokeMethod<String>('catalogueDirectory');
      if (path == null)
        throw const FileSystemException('Save directory unavailable');
      _root = Directory('$path/$name');
    }
    return _root!.create(recursive: true);
  }

  Future<Uint8List> read(String hash) async {
    final dir = await _directory();
    final file = File('${dir.path}/$hash');
    final bytes = await file.readAsBytes();
    if (SavePage(bytes).hash != hash)
      throw const FormatException('Damaged save page');
    _known.add(hash);
    return bytes;
  }

  Future<void> stage(Map<String, dynamic> payload) async {
    for (final page in pagesOf(payload).values.cast<SavePage>()) {
      if (_known.contains(page.hash)) continue;
      final dir = await _directory();
      final file = File('${dir.path}/${page.hash}');
      final pending = File('${file.path}.pending');
      await pending.writeAsBytes(page.bytes, flush: true);
      await pending.rename(file.path);
      _known.add(page.hash);
    }
  }

  Future<void> prune(Map<String, dynamic> payload) async {
    if (_root == null) return;
    final keep = pagesOf(payload).values
        .cast<SavePage>()
        .map((p) => p.hash)
        .toSet();
    try {
      for (final hash in _known.difference(keep)) {
        _known.remove(hash);
        await File('${_root!.path}/$hash').delete();
      }
    } on FileSystemException {
      // Cleanup cannot turn a committed write into a failed transaction.
    }
  }
}
