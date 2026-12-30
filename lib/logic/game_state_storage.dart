import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../persistence/page_files.dart';
import '../persistence/save_pages.dart';

/// A single versioned snapshot keeps completion records and resume data in sync.
class GameStateStorage {
  GameStateStorage([this._injected, PageFiles? files])
    : _files = files ?? PageFiles('campaign-save');
  final PageFiles _files;
  static bool supported(Map<String, dynamic> data) =>
      data['schemaVersion'] == schemaVersion ||
      data['schemaVersion'] == pagedSchema &&
          data[pagesKey] is Map &&
          data['activePages'] is Map;

  final SharedPreferencesAsync? _injected;
  late final _preferences = _injected ?? SharedPreferencesAsync();
  static const schemaVersion = 16;
  static const _key = kDebugMode
      ? 'pathwise.debug.save.v1'
      : 'pathwise.save.v1';
  bool _loaded = false;
  bool _legacy = false;
  bool get isProtected => !_loaded;

  Future<Map<String, dynamic>> load() async {
    final snapshot = await _preferences.getString(_key);
    if (snapshot == null) {
      _loaded = true;
      return {};
    }
    final decoded = jsonDecode(snapshot);
    if (decoded is! Map<String, dynamic> || !supported(decoded)) {
      throw const FormatException('Unsupported saved progress');
    }
    await hydratePages(decoded, _files.read);
    _legacy = decoded['schemaVersion'] == schemaVersion;
    _loaded = true;
    return decoded;
  }

  Future<void> persist(
    Map<String, dynamic> data,
    String json, {
    bool recovering = false,
  }) async {
    if (pagesOf(data).isNotEmpty) await _files.stage(data);
    if (recovering) {
      await restoreProtectedSave(json);
    } else {
      final migrating = _legacy && data['schemaVersion'] == pagedSchema;
      if (migrating) {
        final original = await _preferences.getString(_key);
        if (original != null)
          await _preferences.setString('$_key.previous16', original);
      }
      await save(json);
      _legacy = data['schemaVersion'] == schemaVersion;
      await _files.prune(data);
    }
  }

  void protect() => _loaded = false;

  /// Only an explicitly requested restore may replace an unreadable save.
  /// Keep the original bytes available for recovery outside ordinary reads.
  Future<void> restoreProtectedSave(String snapshot) async {
    if (_loaded) throw StateError('The device save is already available');
    final original = await _preferences.getString(_key);
    if (original != null) {
      await _preferences.setString('$_key.unreadable', original);
    }
    await _preferences.setString(_key, snapshot);
    _loaded = true;
  }

  Future<void> save(String snapshot) async {
    // A failed startup read must not overwrite existing progress.
    if (!_loaded) throw StateError('Local progress is unavailable');
    await _preferences.setString(_key, snapshot);
  }
}
