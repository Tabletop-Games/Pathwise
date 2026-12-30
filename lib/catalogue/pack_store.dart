import 'dart:io';
import 'dart:typed_data';

import 'manifest.dart';

/// Where downloaded packs and the newest verified manifest live.
///
/// A pack becomes visible through [install] only, in one atomic step, and
/// only after it has been verified. Half-written data lives under
/// partial downloads, which readers never see.
abstract interface class PackStore {
  /// Numbers of the packs that are completely installed.
  Future<Set<int>> installed();

  /// The bytes of an installed pack, or null.
  Future<Uint8List?> read(int number);

  /// Makes [bytes] the installed copy of pack [number], all or nothing.
  Future<void> install(int number, Uint8List bytes);

  /// Removes an installed pack, such as one that failed verification later.
  Future<void> remove(int number);

  /// The last manifest and signature file that passed verification.
  Future<(Uint8List, Uint8List)?> readManifest();
  Future<void> writeManifest(Uint8List manifest, Uint8List signature);

  /// Bytes of an interrupted download of [name], or an empty list.
  Future<Uint8List> readPartial(String name);
  Future<void> appendPartial(String name, List<int> bytes);
  Future<void> discardPartial(String name);

  /// Total bytes of installed packs.
  Future<int> installedBytes();
}

/// A [PackStore] in a directory, such as the app's private files folder.
///
/// ```
/// root/packs/pack-000002.pwc      installed packs
/// root/manifest/manifest.bin      newest verified manifest and signature
/// root/partial/*.part             interrupted downloads
/// root/tmp/                       staging for atomic writes
/// ```
final class DirectoryPackStore implements PackStore {
  DirectoryPackStore(this.root)
    : _packs = Directory('${root.path}/packs'),
      _manifest = Directory('${root.path}/manifest'),
      _partial = Directory('${root.path}/partial'),
      _tmp = Directory('${root.path}/tmp');

  final Directory root;
  final Directory _packs;
  final Directory _manifest;
  final Directory _partial;
  final Directory _tmp;
  var _prepared = false;
  var _counter = 0;

  Future<void> _prepare() async {
    if (_prepared) return;
    for (final dir in [_packs, _manifest, _partial, _tmp]) {
      await dir.create(recursive: true);
    }
    // Anything left in staging is from a write that never finished.
    await for (final entry in _tmp.list()) {
      await entry.delete(recursive: true);
    }
    _prepared = true;
  }

  // Keep build 15 private cache keys stable across public filename changes.
  File _packFile(int number) =>
      File('${_packs.path}/${packReleaseTag(number)}.pwc');

  /// Writes [bytes] to [target] by staging a file and renaming it over the
  /// target, so a reader sees the old file or the new one, never part of one.
  Future<void> _atomicWrite(File target, List<int> bytes) async {
    await _prepare();
    final staging = File(
      '${_tmp.path}/${target.uri.pathSegments.last}.${_counter++}',
    );
    final handle = await staging.open(mode: FileMode.write);
    try {
      await handle.writeFrom(bytes);
      await handle.flush();
    } finally {
      await handle.close();
    }
    await staging.rename(target.path);
  }

  @override
  Future<Set<int>> installed() async {
    await _prepare();
    final numbers = <int>{};
    final pattern = RegExp(r'^pack-(\d{6})\.pwc$');
    await for (final entry in _packs.list()) {
      if (entry is! File) continue;
      final match = pattern.firstMatch(entry.uri.pathSegments.last);
      if (match != null) numbers.add(int.parse(match.group(1)!));
    }
    return numbers;
  }

  @override
  Future<Uint8List?> read(int number) async {
    await _prepare();
    final file = _packFile(number);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> install(int number, Uint8List bytes) =>
      _atomicWrite(_packFile(number), bytes);

  @override
  Future<void> remove(int number) async {
    await _prepare();
    final file = _packFile(number);
    if (await file.exists()) await file.delete();
  }

  File get _manifestFile => File('${_manifest.path}/manifest.bin');

  @override
  Future<(Uint8List, Uint8List)?> readManifest() async {
    await _prepare();
    if (!await _manifestFile.exists()) return null;
    final all = await _manifestFile.readAsBytes();
    if (all.length < 4) return null;
    final length = ByteData.sublistView(all).getUint32(0, Endian.little);
    if (4 + length > all.length) return null;
    return (
      Uint8List.sublistView(all, 4, 4 + length),
      Uint8List.sublistView(all, 4 + length),
    );
  }

  @override
  Future<void> writeManifest(Uint8List manifest, Uint8List signature) {
    // One file, one rename: the manifest and its signature can never be
    // from two different publications.
    final out = BytesBuilder()
      ..add(
        (ByteData(
          4,
        )..setUint32(0, manifest.length, Endian.little)).buffer.asUint8List(),
      )
      ..add(manifest)
      ..add(signature);
    return _atomicWrite(_manifestFile, out.takeBytes());
  }

  File _partialFile(String name) =>
      File('${_partial.path}/${name.replaceFirst('.pwlp.', '.pwc.')}.part');

  @override
  Future<Uint8List> readPartial(String name) async {
    await _prepare();
    final file = _partialFile(name);
    return await file.exists() ? file.readAsBytes() : Uint8List(0);
  }

  @override
  Future<void> appendPartial(String name, List<int> bytes) async {
    await _prepare();
    await _partialFile(name).writeAsBytes(bytes, mode: FileMode.append);
  }

  @override
  Future<void> discardPartial(String name) async {
    await _prepare();
    final file = _partialFile(name);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<int> installedBytes() async {
    var total = 0;
    for (final number in await installed()) {
      total += await _packFile(number).length();
    }
    return total;
  }
}
