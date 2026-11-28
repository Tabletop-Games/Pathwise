import 'dart:convert';
import 'dart:io';

import 'package:pathwise/logic/engine/spec.dart';

/// Format of the files a validation run writes. Bump when they change.
const storageFormat = 1;

const _commit = String.fromEnvironment('ENGINE_REV');
const _sourceHash = String.fromEnvironment('ENGINE_HASH');
const _dirty = String.fromEnvironment('ENGINE_DIRTY');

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

/// What generated a set of results. Results from different identities are
/// never mixed.
final class EngineIdentity {
  const EngineIdentity({
    required this.commit,
    required this.sourceHash,
    required this.dirty,
  });

  /// The git commit the engine was built from, or `unknown`.
  final String commit;

  /// Hash of the engine sources under `lib/logic`, so uncommitted edits to
  /// them change it. It decides compatibility.
  final String sourceHash;

  /// Whether the engine sources differed from the commit when this was built.
  final bool dirty;

  int get generationVersionNumber => generationVersion;

  String get id => '$generationVersion-$sourceHash';

  Map<String, Object?> toJson() => {
    'commit': commit,
    'sourceHash': sourceHash,
    'dirty': dirty,
    'generationVersion': generationVersion,
  };

  @override
  String toString() =>
      'v$generationVersion $sourceHash (commit $commit${dirty ? ', modified' : ''})';
}

/// The identity compiled into this executable, or computed from the working
/// copy when running from source.
EngineIdentity engineIdentity() {
  if (_sourceHash.isNotEmpty) {
    return EngineIdentity(
      commit: _commit.isEmpty ? 'unknown' : _commit,
      sourceHash: _sourceHash,
      dirty: _dirty == 'true',
    );
  }
  final root = Directory('lib/logic');
  if (!root.existsSync()) {
    stderr.writeln(
      'Run from the repository root, or build with tool/validate.sh so the '
      'engine identity is compiled in.',
    );
    exit(2);
  }
  var commit = 'unknown';
  var dirty = false;
  try {
    final head = Process.runSync('git', ['rev-parse', '--short=12', 'HEAD']);
    if (head.exitCode == 0) commit = (head.stdout as String).trim();
    final status = Process.runSync('git', [
      'status',
      '--porcelain',
      '--',
      'lib/logic',
    ]);
    dirty = status.exitCode == 0 && (status.stdout as String).trim().isNotEmpty;
  } on ProcessException {
    // No git: the source hash still identifies the engine.
  }
  return EngineIdentity(
    commit: commit,
    sourceHash: sourceTreeHash(root),
    dirty: dirty,
  );
}

/// The sources under `lib/logic` that decide which board a spec produces and
/// whether it is certified. Other files there (ads, billing, sound) do not,
/// so editing them leaves the engine identity unchanged.
bool isEngineSource(String path) {
  final normal = path.replaceAll('\\', '/');
  if (!normal.endsWith('.dart')) return false;
  if (normal.contains('/engine/')) return true;
  const names = {
    'puzzle.dart',
    'puzzle_solver.dart',
    'puzzle_profile.dart',
    'puzzle_random.dart',
    'puzzle_generator.dart',
    'game_controller.dart',
  };
  return names.contains(normal.substring(normal.lastIndexOf('/') + 1));
}

/// Hash of the paths and contents of the engine sources under [root].
String sourceTreeHash(Directory root) {
  final files =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => isEngineSource(file.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  var hash = 0xcbf29ce484222325;
  for (final file in files) {
    final relative = file.path.replaceAll('\\', '/');
    hash = fnv64(utf8.encode('$relative\u0000'), hash);
    hash = fnv64(file.readAsBytesSync(), hash);
  }
  return hex64(hash).substring(0, 12);
}
