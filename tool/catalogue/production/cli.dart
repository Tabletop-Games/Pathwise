import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:pathwise/catalogue/bytes.dart' show hashText, hexOf;
import 'package:pathwise/catalogue/config.dart';
import 'package:pathwise/catalogue/manifest.dart';
import 'package:pathwise/catalogue/pack.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/catalogue/versions.dart';
import 'package:pathwise/logic/engine/construct.dart' show GenerationStats;
import 'package:pathwise/logic/engine/difficulty.dart' show bandRange;
import 'package:pathwise/logic/engine/render.dart';
import 'package:pathwise/logic/engine/schedule.dart';

import '../identity.dart' show EngineIdentity;
import '../runner.dart' show formatDuration;
import '../store.dart' show LevelSet;
import 'candidate.dart';
import 'export.dart';
import 'keys.dart';
import 'ledger.dart';
import 'pool.dart';
import 'produce.dart';
import 'publish.dart';
import 'verify.dart';
import 'workspace.dart';

/// A command line mistake. The message is printed and the exit code is 2.
final class UsageError implements Exception {
  const UsageError(this.message);
  final String message;
}

String _need(Map<String, String> flags, String name) =>
    flags[name] ?? (throw UsageError('--$name is required'));

int _int(Map<String, String> flags, String name, int fallback) {
  final text = flags[name];
  if (text == null) return fallback;
  return int.tryParse(text.replaceAll('_', '')) ??
      (throw UsageError('--$name must be a number'));
}

int _defaultWorkers() => math.max(1, Platform.numberOfProcessors - 2);

ProductionDir _dir(Map<String, String> flags) =>
    ProductionDir(Directory(_need(flags, 'dir')));

/// Creates or opens the production directory for [flags].
ProductionConfig _openConfig(
  ProductionDir dir,
  Map<String, String> flags,
  EngineIdentity identity, {
  required bool create,
}) {
  final existing = dir.readConfig();
  if (existing != null) {
    final size = flags['pack-size'];
    if (size != null && int.parse(size) != existing.packSize) {
      throw UsageError(
        'This directory was created with --pack-size ${existing.packSize}. '
        'Pack size cannot change once levels are accepted.',
      );
    }
    final channel = flags['channel'];
    if (channel != null && channel != existing.channel) {
      throw UsageError(
        'This directory is a ${existing.channel} catalogue. A catalogue '
        'cannot change channel.',
      );
    }
    return existing;
  }
  if (!create) throw UsageError('No production run in ${dir.root.path}');
  final channel = flags['channel'] ?? 'production';
  if (channel != 'production' && channel != 'development') {
    throw const UsageError('--channel is production or development');
  }
  final packSize = _int(flags, 'pack-size', productionPackSize);
  if (channel == 'production' && packSize != productionPackSize) {
    throw const UsageError(
      'Production packs hold exactly $productionPackSize levels. Use '
      '--channel development for smaller fixture packs.',
    );
  }
  final config = ProductionConfig(
    packSize: packSize,
    channel: channel,
    strictBand: !flags.containsKey('band-window'),
    engines: [],
  )..slotFor(identity);
  dir.writeConfig(config);
  return config;
}

String _bar(Progress p, {required bool interactive}) {
  final percent = p.total == 0 ? 100.0 : 100 * p.done / p.total;
  final top = p.rejections.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final why = top.take(3).map((e) => '${e.key} ${e.value}').join(', ');
  return 'level ${p.head == 0 ? '-' : p.head}  ${p.done}/${p.total} '
      '(${percent.toStringAsFixed(1)}%)  ${p.levelsPerSecond.toStringAsFixed(1)} lvl/s  '
      '${p.candidatesPerSecond.toStringAsFixed(1)} cand/s  '
      'ETA ${formatDuration(p.etaSeconds)}  unresolved ${p.unresolved}'
      '${why.isEmpty ? '' : '  rejected: $why'}';
}

/// `produce` and `retry`: generates accepted levels into the directory.
Future<int> produceCommand(
  Map<String, String> flags,
  EngineIdentity identity, {
  bool retry = false,
  bool resume = false,
}) async {
  final dir = _dir(flags);
  final config = _openConfig(dir, flags, identity, create: !resume && !retry);
  final slot = config.slotFor(identity);
  final String range;
  if (flags.containsKey('levels')) {
    range = flags['levels']!;
  } else if (config.target != null && (resume || retry)) {
    range = config.target!;
  } else {
    throw const UsageError('--levels is required, such as --levels 1-10000');
  }
  final LevelSet wanted;
  try {
    wanted = LevelSet.parse(range);
  } on FormatException catch (error) {
    throw UsageError(error.message);
  }
  if (wanted.levels.last > maxCatalogueLevels) {
    throw const UsageError(
      'A catalogue has at most $maxCatalogueLevels levels: pack numbers have '
      'six digits',
    );
  }

  final state = ProductionState.open(dir);
  final unresolvedLog = UnresolvedLog(dir.unresolved);
  final unresolved = {
    for (final e in unresolvedLog.read().entries)
      if (!state.has(e.key)) e.key: e.value,
  };
  final List<int> todo;
  final Map<int, UnresolvedLevel> previous;
  if (retry) {
    todo = [
      for (final level in wanted.levels)
        if (unresolved.containsKey(level)) level,
    ];
    previous = unresolved;
  } else {
    todo = [
      for (final level in wanted.levels)
        if (!state.has(level) && !unresolved.containsKey(level)) level,
    ];
    previous = const {};
  }
  final skipped = wanted.levels.where(unresolved.containsKey).length;

  // One engine produces a whole pack, so every pack stays reproducible from
  // one set of sources.
  for (final level in todo) {
    final first = firstLevelOfPack(
      packNumberFor(level, config.packSize),
      config.packSize,
    );
    for (final probe in [first, first + config.packSize - 1]) {
      if (state.has(probe) && state.entryOf(probe).engine != slot) {
        final started = config.engines[state.entryOf(probe).engine].id;
        state.close();
        throw UsageError(
          'Pack ${packNumberFor(level, config.packSize)} already has levels '
          'from another engine ($started); this build is ${identity.id}. '
          'Finish the pack with the engine that started it, or start a new '
          'pack with this one.',
        );
      }
    }
  }
  config.target = range;
  dir.writeConfig(config);
  if (dir.stop.existsSync()) dir.stop.deleteSync();

  final workers = _int(flags, 'workers', _defaultWorkers());
  final budget = _int(flags, 'budget', retry ? 400 : 200);
  if (budget < 1 || budget > maxCandidate + 1) {
    throw UsageError('--budget is between 1 and ${maxCandidate + 1}');
  }
  stdout
    ..writeln('Engine   $identity')
    ..writeln(
      'Channel  ${config.channel}, packs of ${config.packSize}, '
      '${config.strictBand ? 'exact band' : 'band window'}',
    )
    ..writeln(
      '${retry ? 'Retrying' : 'Producing'} ${todo.length} levels of '
      '${wanted.length} ($range); ${state.accepted} accepted already'
      '${skipped > 0 && !retry ? ', $skipped unresolved are skipped (use retry)' : ''}',
    )
    ..writeln(
      '$workers workers, up to $budget candidates per level, '
      'STOP file: ${dir.stop.path}',
    );
  if (todo.isEmpty) {
    stdout.writeln('Nothing to do.');
    state.close();
    return unresolved.isEmpty ? 0 : 1;
  }

  var interrupted = false;
  final sub = ProcessSignal.sigint.watch().listen((_) {
    if (interrupted) exit(130);
    interrupted = true;
    stdout.writeln(
      '\nStopping after the candidates in flight. Press Ctrl-C again to '
      'quit at once; nothing accepted is lost either way.',
    );
  });
  final runner = workers <= 0
      ? InlineRunner(
          strictBand: config.strictBand,
          play: !flags.containsKey('no-play'),
        )
      : await IsolateRunner.start(
          workers,
          strictBand: config.strictBand,
          play: !flags.containsKey('no-play'),
        );
  final interactive = stdout.hasTerminal;
  final checkClock = Stopwatch()..start();
  final summary = await produce(
    dir: dir,
    state: state,
    engineSlot: slot,
    runner: runner,
    levels: todo,
    budget: budget,
    previous: previous,
    similarity: double.tryParse(flags['similarity'] ?? '') ?? defaultSimilarity,
    shouldStop: () {
      if (interrupted) return true;
      // The STOP file is looked for twice a second, not on every result.
      if (checkClock.elapsedMilliseconds < 500) return false;
      checkClock.reset();
      return dir.stop.existsSync();
    },
    onProgress: (p) {
      final line = _bar(p, interactive: interactive);
      if (interactive) {
        stdout.write('\r${line.padRight(110)}');
      } else if (p.done % 50 == 0 || p.done == p.total) {
        stdout.writeln(line);
      }
    },
  );
  await runner.close();
  await sub.cancel();
  state.close();
  stdout.writeln();
  final p = summary.progress;
  stdout.writeln(
    '${p.accepted} accepted, ${p.unresolved} unresolved in '
    '${formatDuration(p.seconds)} (${p.candidates} candidates)',
  );
  if (summary.unresolvedLevels.isNotEmpty) {
    stdout.writeln(
      'Unresolved: ${summary.unresolvedLevels.take(20).join(', ')}'
      '${summary.unresolvedLevels.length > 20 ? ', ...' : ''}\n'
      'See why with: validate_catalogue inspect --dir ${dir.root.path} --unresolved\n'
      'Try again with more candidates: validate_catalogue retry --dir '
      '${dir.root.path} --budget ${budget * 2}',
    );
  }
  if (summary.stopped) {
    stdout.writeln(
      'Stopped. Continue with: validate_catalogue resume --dir ${dir.root.path}',
    );
    return 3;
  }
  return summary.unresolvedLevels.isEmpty ? 0 : 1;
}

/// `status`: where a production directory stands.
int statusCommand(Map<String, String> flags, EngineIdentity identity) {
  final dir = _dir(flags);
  final config = dir.readConfig();
  if (config == null) throw UsageError('No production run in ${dir.root.path}');
  final state = ProductionState.open(dir);
  final unresolved = [
    for (final e in UnresolvedLog(dir.unresolved).read().entries)
      if (!state.has(e.key)) e.key,
  ]..sort();
  var contiguous = 0;
  while (state.has(contiguous + 1)) {
    contiguous++;
  }
  stdout
    ..writeln('Directory   ${dir.root.path}')
    ..writeln(
      'Channel     ${config.channel}, packs of ${config.packSize}, '
      '${config.strictBand ? 'exact band' : 'band window'}',
    )
    ..writeln(
      'Accepted    ${state.accepted} levels, 1-$contiguous unbroken, '
      'highest ${state.highest}',
    )
    ..writeln(
      'Unresolved  ${unresolved.length}'
      '${unresolved.isEmpty ? '' : ': ${unresolved.take(20).join(', ')}'}',
    )
    ..writeln('Engines');
  for (final engine in config.engines) {
    stdout.writeln(
      '  ${engine.slot}  ${engine.id}  commit ${engine.commit}'
      '${engine.dirty ? ' (modified)' : ''}'
      '${engine.id == identity.id ? '  <- this build' : ''}',
    );
  }
  if (dir.status.existsSync()) {
    stdout.writeln('Last run    ${dir.status.readAsStringSync().trim()}');
  }
  final stats = ProductionStats.read(dir.stats);
  if (stats.candidates > 0) {
    stdout.writeln(
      'Candidates  ${stats.candidates} for ${stats.accepted} accepted '
      '(${(stats.candidates / math.max(1, stats.accepted + stats.unresolved)).toStringAsFixed(2)} per level), '
      '${(stats.candidateMilliseconds / 1000 / 3600).toStringAsFixed(2)} CPU-hours',
    );
    final rejects = stats.rejections.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    stdout.writeln('Rejections');
    for (final entry in rejects.take(12)) {
      stdout.writeln('  ${entry.key.padRight(26)} ${entry.value}');
    }
    stdout.writeln('Candidates needed per accepted level');
    for (final entry in stats.needed.entries) {
      stdout.writeln('  ${entry.key.padRight(4)} ${entry.value}');
    }
    stdout.writeln('By band (accepted / candidates)');
    for (final band in stats.candidatesByBand.keys) {
      stdout.writeln(
        '  ${band.padRight(13)} ${stats.acceptedByBand[band] ?? 0} / '
        '${stats.candidatesByBand[band]}',
      );
    }
  }
  state.close();
  return unresolved.isEmpty ? 0 : 1;
}

/// `inspect`: one level, or the unresolved ones.
int inspectCommand(Map<String, String> flags) {
  final dir = _dir(flags);
  final config = dir.readConfig();
  if (config == null) throw UsageError('No production run in ${dir.root.path}');
  if (flags.containsKey('unresolved')) {
    final state = ProductionState.open(dir);
    final list =
        UnresolvedLog(dir.unresolved)
            .read()
            .values
            .where((e) => !state.has(e.level))
            .toList()
          ..sort((a, b) => a.level.compareTo(b.level));
    state.close();
    if (list.isEmpty) {
      stdout.writeln('No unresolved levels.');
      return 0;
    }
    for (final entry in list) {
      final spec = campaignSpec(entry.level);
      final why = entry.reasons.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      stdout.writeln(
        'level ${entry.level}: ${spec.band.name} ${spec.archetype.name} '
        '${spec.size}x${spec.size} ${mechanicLabel(spec)}, '
        '${entry.candidates} candidates tried\n    '
        '${why.take(6).map((e) => '${e.key} ${e.value}').join(', ')}',
      );
    }
    return 1;
  }
  final level = int.parse(_need(flags, 'level'));
  final state = ProductionState.open(dir);
  try {
    if (!state.has(level)) {
      stdout.writeln('Level $level is not accepted.');
      final entry = UnresolvedLog(dir.unresolved).read()[level];
      if (entry != null) stdout.writeln(jsonEncode(entry.toJson()));
      return 1;
    }
    final entry = state.entryOf(level);
    final decoded = decodeLevel(entry.record);
    final spec = campaignSpec(level);
    final profile = decoded.board.profile!;
    stdout
      ..writeln(
        'Level $level: ${spec.band.name} ${spec.archetype.name} '
        '${spec.size}x${spec.size} requested; '
        'built ${profile.band.name} ${profile.archetype.name} '
        '${decoded.board.puzzle.size}x${decoded.board.puzzle.size}',
      )
      ..writeln(
        'candidate ${entry.candidate}, style ${decoded.style.name}, engine '
        '${config.engines[entry.engine].id}, ${entry.milliseconds} ms, '
        '${entry.record.length} bytes, difficulty '
        '${profile.difficulty.toStringAsFixed(1)}, tier ${profile.hardestTier}, '
        'expected ${profile.expectedSolveMs} ms',
      )
      ..writeln(
        describeBoard(decoded.board.puzzle, route: decoded.board.solution),
      );
    return 0;
  } finally {
    state.close();
  }
}

/// `explain`: why candidates for one level are accepted or rejected.
int explainCommand(Map<String, String> flags) {
  final level = int.parse(_need(flags, 'level'));
  final count = _int(flags, 'candidates', 200);
  final strict = !flags.containsKey('band-window');
  final base = campaignSpec(level);
  final (low, high) = bandRange(base.band);
  stdout.writeln(
    'Level $level: ${base.band.name} ${base.archetype.name} '
    '${base.size}x${base.size} ${mechanicLabel(base)}, style ${base.style.name}; '
    'band ${base.band.name} is difficulty $low to $high',
  );
  final reasons = <String, int>{};
  final frontier = <double>[];
  final accepted = <int>[];
  var milliseconds = 0;
  for (var c = 0; c < count; c++) {
    final stats = GenerationStats();
    final outcome = generateCandidate(
      level,
      c,
      strictBand: strict,
      statsOut: stats,
    );
    milliseconds += outcome.milliseconds;
    frontier.addAll(stats.frontier);
    if (outcome.valid) {
      accepted.add(c);
      reasons.update('accepted', (n) => n + 1, ifAbsent: () => 1);
    } else {
      reasons.update(outcome.primary, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final sorted = reasons.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final entry in sorted) {
    stdout.writeln('  ${entry.key.padRight(26)} ${entry.value}');
  }
  if (frontier.isNotEmpty) {
    frontier.sort();
    String q(double f) =>
        frontier[((frontier.length - 1) * f).round()].toStringAsFixed(1);
    stdout.writeln(
      '  difficulty at the logic frontier: min ${q(0)}, median ${q(.5)}, max ${q(1)}',
    );
  }
  stdout.writeln(
    '  ${(milliseconds / count).toStringAsFixed(0)} ms per candidate; '
    'accepted candidates: ${accepted.take(10).join(', ')}',
  );
  return accepted.isEmpty ? 1 : 0;
}

/// `bench`: candidate throughput at several worker counts.
Future<int> benchCommand(
  Map<String, String> flags,
  EngineIdentity identity,
) async {
  final counts = [
    for (final part in (flags['workers'] ?? '1,4,6,8,10').split(','))
      int.parse(part.trim()),
  ];
  final first = _int(flags, 'first', 1);
  final last = _int(flags, 'last', 100000);
  final count = _int(flags, 'levels', 240);
  final stride = math.max(1, (last - first + 1) ~/ count);
  final levels = [
    for (var i = 0; i < count && first + i * stride <= last; i++)
      first + i * stride,
  ];
  stdout
    ..writeln(
      'Candidate throughput: first candidate of ${levels.length} levels '
      'spread over $first-$last',
    )
    ..writeln('Engine $identity')
    ..writeln(
      'workers   cand/s   speed-up   per worker   accepted at first try',
    );
  double? base;
  for (final workers in counts) {
    final runner = await IsolateRunner.start(workers);
    final watch = Stopwatch()..start();
    final results = await Future.wait([
      for (final level in levels) runner.run(level, 0),
    ]);
    watch.stop();
    await runner.close();
    final rate = levels.length / (watch.elapsedMilliseconds / 1000);
    base ??= rate;
    final valid = results.where((r) => r.valid).length;
    stdout.writeln(
      '${workers.toString().padLeft(7)}  ${rate.toStringAsFixed(1).padLeft(7)}  '
      '${(rate / base).toStringAsFixed(2).padLeft(8)}x  '
      '${(rate / workers).toStringAsFixed(2).padLeft(11)}   '
      '${(100 * valid / results.length).toStringAsFixed(0)}%',
    );
  }
  stdout.writeln(
    'Levels per second = candidates per second / candidates needed per level '
    '(see status after a run). 10,000 levels take about '
    '10000 * needed / rate seconds.',
  );
  return 0;
}

/// `export`: complete packs to a directory, with an unsigned manifest.
int exportCommand(Map<String, String> flags) {
  final dir = _dir(flags);
  final config = dir.readConfig();
  if (config == null) throw UsageError('No production run in ${dir.root.path}');
  final out = Directory(_need(flags, 'out'));
  final manifestFile = File('${out.path}/manifest.json');
  final previous = manifestFile.existsSync()
      ? Manifest.parse(manifestFile.readAsBytesSync())
      : null;
  final version = _int(
    flags,
    'catalogue-version',
    (previous?.catalogueVersion ?? 0) + 1,
  );
  final state = ProductionState.open(dir);
  try {
    final result = exportPacks(
      dir: dir,
      state: state,
      config: config,
      out: out,
      target: PublishTarget(
        packagePrefix: flags['package-prefix'] ?? 'pathwise-catalogue',
        packsPerPackage: _int(flags, 'packs-per-package', 25),
        version: flags['version'] ?? '1.0.0',
        tag: flags['tag'] ?? 'catalogue-v$version',
      ),
      catalogueVersion: version,
      allowShort: flags.containsKey('allow-short'),
    );
    writeExportReport(out, result);
    stdout
      ..writeln(
        'Catalogue version $version: ${result.manifest.totalLevels} levels in '
        '${result.manifest.packs.length} packs (${result.newPacks.length} new, '
        '${result.reusedPacks.length} unchanged)',
      )
      ..writeln('Wrote ${out.path}/manifest.json. Sign it next:')
      ..writeln(
        '  validate_catalogue sign --manifest ${out.path} --key KEYDIR/signing.key --key-id ID',
      );
    for (final entry in result.skippedPacks.entries) {
      stdout.writeln('Pack ${entry.key} not exported: ${entry.value}');
    }
    return 0;
  } on StateError catch (error) {
    stderr.writeln(error.message);
    return 1;
  } finally {
    state.close();
  }
}

/// `keygen`.
int keygenCommand(Map<String, String> flags) {
  final id = _need(flags, 'key-id');
  final key = generateSigningKey(Directory(_need(flags, 'out')), id);
  stdout
    ..writeln(
      'Wrote ${flags['out']}/signing.key (secret, keep it private) and signing.pub',
    )
    ..writeln('Key id      $id')
    ..writeln('Public key  ${hexOf(key.publicKey)}')
    ..writeln('Back up signing.key somewhere safe and never commit it.');
  return 0;
}

/// `sign`.
int signCommand(Map<String, String> flags) {
  final dir = Directory(_need(flags, 'manifest'));
  final file = signManifestFile(
    dir,
    File(_need(flags, 'key')),
    _need(flags, 'key-id'),
  );
  stdout.writeln('Wrote ${file.path}');
  return 0;
}

List<TrustedKey> _trusted(Map<String, String> flags) {
  if (flags.containsKey('config')) {
    return CatalogueConfig.parse(File(flags['config']!).readAsStringSync())
        .keys;
  }
  if (flags.containsKey('pub')) return [readPublicKey(File(flags['pub']!))];
  throw const UsageError('--pub FILE or --config FILE is required');
}

/// `verify-packs`.
int verifyCommand(Map<String, String> flags) {
  final report = verifyCatalogue(
    Directory(_need(flags, 'packs')),
    keys: _trusted(flags),
    requireProduction: flags.containsKey('production'),
    recertifyEvery: _int(flags, 'recertify-every', 0),
    log: stdout.hasTerminal ? (line) => stdout.write('\r$line   ') : null,
  );
  if (stdout.hasTerminal) stdout.writeln();
  for (final error in report.errors.take(50)) {
    stderr.writeln('ERROR $error');
  }
  if (report.errors.length > 50) {
    stderr.writeln('... and ${report.errors.length - 50} more');
  }
  final manifest = report.manifest;
  stdout.writeln(
    '${report.packs} packs, ${report.levels} levels, ${report.bytes} bytes'
    '${manifest == null ? '' : ', catalogue ${manifest.catalogueVersion} (${manifest.channel}), signed by ${report.keyId}'}'
    '${report.recertified > 0 ? ', ${report.recertified} levels re-certified' : ''}',
  );
  stdout.writeln(
    report.ok ? 'VERIFIED' : 'FAILED: ${report.errors.length} problems',
  );
  return report.ok ? 0 : 1;
}

/// `reproduce`: rebuilds a published level from the candidate number stored in
/// its pack and checks that the result is the same board, byte for byte.
///
/// A published level is never replaced. This is the recovery path for when
/// the production directory is lost: it proves the generator source still
/// reproduces the level, or says plainly that it does not.
int reproduceCommand(Map<String, String> flags, EngineIdentity identity) {
  final packs = Directory(_need(flags, 'packs'));
  final level = int.parse(_need(flags, 'level'));
  final manifest = Manifest.parse(
    File('${packs.path}/manifest.json').readAsBytesSync(),
  );
  final entry = manifest.entryForLevel(level);
  if (entry == null) throw UsageError('Level $level is not in the manifest');
  final reader = PackReader.parse(
    File('${packs.path}/${entry.file}').readAsBytesSync(),
  );
  final stored = reader.recordFor(level);
  final decoded = decodeLevel(stored);
  final sameEngine = reader.header.engine == hashText(identity.id);
  final outcome = generateCandidate(
    level,
    decoded.candidate,
    strictBand: false,
  );
  final rebuilt = outcome.record;
  final same =
      rebuilt != null &&
      rebuilt.length == stored.length &&
      [for (var i = 0; i < stored.length; i++) rebuilt[i] == stored[i]]
          .every((equal) => equal);
  stdout.writeln(
    'Level $level, candidate ${decoded.candidate}: '
    '${same ? 'reproduced exactly' : 'NOT reproduced'}'
    '${sameEngine ? '' : ' (this build is ${identity.id}, the pack was made by another engine)'}',
  );
  if (!same) {
    stdout.writeln(
      'Check out the engine that produced the pack (see the pack header and '
      'the commit recorded in the production directory) and run again.',
    );
  }
  return same ? 0 : 1;
}

/// `sizes`.
int sizesCommand(Map<String, String> flags) {
  stdout.write(sizeReport(Directory(_need(flags, 'packs'))));
  return 0;
}

/// `publish-prepare`.
int publishCommand(Map<String, String> flags) {
  final packs = Directory(_need(flags, 'packs'));
  final manifest = Manifest.parse(
    File('${packs.path}/manifest.json').readAsBytesSync(),
  );
  final newest = manifest.packs.last;
  final prefix =
      (flags['package-prefix'] ??
      newest.package.replaceFirst(RegExp(r'-\d+$'), ''));
  final plan = preparePublish(
    packs: packs,
    out: Directory(_need(flags, 'out')),
    version: flags['version'] ?? newest.version,
    tag: flags['tag'] ?? newest.tag,
    repository: _need(flags, 'repo'),
    manifestPackage: flags['manifest-package'] ?? '$prefix-manifest',
    license: File(flags['license'] ?? 'LICENSE'),
  );
  stdout.writeln(
    'Prepared ${plan.directory.path}. Nothing was published. To publish:',
  );
  for (final command in plan.commands) {
    stdout.writeln('  $command');
  }
  stdout.writeln(
    '(also in ${plan.directory.path}/publish.sh; publish the manifest last)',
  );
  return 0;
}

/// `bundle`.
int bundleCommand(Map<String, String> flags) {
  final packs = Directory(_need(flags, 'packs'));
  final manifest = Manifest.parse(
    File('${packs.path}/manifest.json').readAsBytesSync(),
  );
  final key = readPublicKey(File(_need(flags, 'pub')));
  final prefix = manifest.packs.first.package.replaceFirst(
    RegExp(r'-\d+$'),
    '',
  );
  final numbers = [
    for (final part in (flags['pack-numbers'] ?? '1').split(','))
      int.parse(part.trim()),
  ];
  final json = catalogueConfigJson(
    channel: manifest.channel,
    keys: [key],
    repository: _need(flags, 'repo'),
    manifestPackage: flags['manifest-package'] ?? '$prefix-manifest',
  );
  final written = bundleCatalogue(
    packs: packs,
    assets: Directory(flags['assets'] ?? 'assets/catalogue'),
    packNumbers: numbers,
    configJson: json,
  );
  stdout.writeln(
    'Bundled ${written.join(', ')} with the ${manifest.channel} manifest into '
    '${flags['assets'] ?? 'assets/catalogue'}.',
  );
  return 0;
}

/// `check-release`.
int checkReleaseCommand(Map<String, String> flags) {
  final errors = checkReleaseCatalogue(
    Directory(flags['assets'] ?? 'assets/catalogue'),
  );
  for (final error in errors) {
    stderr.writeln('NOT FIT TO RELEASE: $error');
  }
  if (errors.isEmpty) {
    stdout.writeln('The bundled catalogue is production-certified and signed.');
  }
  return errors.isEmpty ? 0 : 1;
}
