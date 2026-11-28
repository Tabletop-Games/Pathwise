import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../lib/logic/engine/level_salts.dart';
import 'catalogue/identity.dart';
import 'catalogue/modes.dart';
import 'catalogue/report.dart';
import 'catalogue/runner.dart';
import 'catalogue/store.dart';

const _usage = '''
Validates the campaign catalogue: generates every level, certifies it and
checks it against the acceptance criteria in docs/puzzle-engine.md.

  validate_catalogue run     --dir DIR [--levels 1-100000] [--workers N]
                             [--chunk 25] [--verify-every 25] [--no-play]
                             [--restart] [--print-fingerprints]
  validate_catalogue resume  --dir DIR [--workers N]
  validate_catalogue status  --dir DIR
  validate_catalogue stop    --dir DIR
  validate_catalogue report  --dir DIR [--confirm-duplicates N]
  validate_catalogue rerun   --from DIR --dir NEWDIR [--workers N]
  validate_catalogue bench   [--workers 1,4,6,8,10] [--levels 240]
                             [--first 1] [--last 100000]
  validate_catalogue modes   [--daily 120] [--attack 40]
  validate_catalogue emit-salts --dir DIR [--out lib/logic/engine/level_salts.dart]

Exit codes: 0 accepted, 1 criteria not met, 2 bad usage or incompatible
results, 3 stopped before finishing (resume with `resume`).''';

Map<String, String> _flags(List<String> args) {
  final flags = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) throw FormatException('Unexpected "$arg"');
    final name = arg.substring(2);
    if (const {'no-play', 'restart', 'print-fingerprints'}.contains(name)) {
      flags[name] = 'true';
    } else {
      if (i + 1 >= args.length) throw FormatException('--$name needs a value');
      flags[name] = args[++i];
    }
  }
  return flags;
}

Never _die(String message, [int code = 2]) {
  stderr.writeln(message);
  exit(code);
}

int _defaultWorkers() => math.max(1, Platform.numberOfProcessors - 2);

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == 'help' || args.first == '--help') {
    stdout.writeln(_usage);
    return;
  }
  final command = args.first;
  final Map<String, String> flags;
  try {
    flags = _flags(args.skip(1).toList());
  } on FormatException catch (error) {
    _die('${error.message}\n$_usage');
  }
  final identity = engineIdentity();

  switch (command) {
    case 'run':
    case 'resume':
      await _run(command, flags, identity);
    case 'rerun':
      await _rerun(flags, identity);
    case 'status':
      _status(flags, identity);
    case 'stop':
      final store = RunStore(Directory(flags['dir'] ?? _die('--dir is required')));
      if (!store.exists) _die('No run in ${store.directory.path}');
      store.stopFile.writeAsStringSync('stop');
      stdout.writeln('Stop requested. The run finishes its chunks in flight.');
    case 'report':
      _report(flags);
    case 'bench':
      await _bench(flags, identity);
    case 'modes':
      _modes(flags);
    case 'emit-salts':
      _emitSalts(flags);
    default:
      _die('Unknown command "$command"\n$_usage');
  }
}

Future<void> _run(
  String command,
  Map<String, String> flags,
  EngineIdentity identity, {
  LevelSet? forcedLevels,
}) async {
  final dir = flags['dir'] ?? _die('--dir is required');
  final store = RunStore(Directory(dir));
  final existing = store.readManifest();
  final LevelSet levels;
  if (forcedLevels != null) {
    levels = forcedLevels;
  } else if (command == 'resume') {
    if (existing == null) _die('Nothing to resume in $dir');
    levels = LevelSet.parse(existing.levels);
  } else {
    try {
      levels = LevelSet.parse(flags['levels'] ?? '1-1000');
    } on FormatException catch (error) {
      _die(error.message);
    }
  }
  final manifest = RunManifest(
    identity: identity,
    levels: levels.describe(),
    chunk: int.parse(flags['chunk'] ?? '${existing?.chunk ?? 25}'),
    verifyEvery: int.parse(flags['verify-every'] ?? '${existing?.verifyEvery ?? 25}'),
    play: !flags.containsKey('no-play') && (existing?.play ?? true),
    created: DateTime.now().toUtc().toIso8601String(),
  );
  if (flags.containsKey('restart')) store.clear();
  final current = store.readManifest();
  if (current != null) {
    final reason = current.incompatibility(manifest);
    if (reason != null) {
      _die(
        'Cannot continue the run in $dir: $reason.\n'
        'Its results were made by ${current.identity}. This build is $identity.\n'
        'Results from different engines are never mixed. Use a new --dir, or '
        '--restart to discard the old results.',
      );
    }
    stdout.writeln('Resuming: ${current.identity}');
  } else {
    store.create(manifest);
    stdout.writeln('Starting: $identity');
  }
  final workers = int.parse(flags['workers'] ?? '${_defaultWorkers()}');
  stdout.writeln(
    '${levels.length} levels (${levels.describe()}), $workers workers, '
    'chunks of ${manifest.chunk}, regenerating every ${manifest.verifyEvery}th level',
  );
  final summary = await runValidation(
    store: store,
    levels: levels,
    workers: workers,
    chunk: manifest.chunk,
    verifyEvery: manifest.verifyEvery,
    play: manifest.play,
    printFingerprints: flags.containsKey('print-fingerprints'),
  );
  stdout.writeln(
    '${summary.processed} levels in ${formatDuration(summary.seconds)} '
    '(${(summary.processed / math.max(summary.seconds, 0.001)).toStringAsFixed(1)}/s)',
  );
  if (summary.interrupted) {
    stdout.writeln('Stopped. Continue with: validate_catalogue resume --dir $dir');
    exit(3);
  }
  final accepted = _writeReport(store, manifest, confirm: 0);
  exit(accepted ? 0 : 1);
}

bool _writeReport(RunStore store, RunManifest manifest, {required int confirm}) {
  final loaded = store.load();
  final records = loaded.records;
  final checks = <String>[];
  if (confirm > 0) {
    var left = confirm;
    for (final group in findDuplicates(records)) {
      for (final level in group.levels.skip(1)) {
        if (left-- <= 0) break;
        checks.add(
          '${group.levels.first} and $level: '
          '${confirmDuplicate(group.levels.first, level)}',
        );
      }
    }
  }
  final report = buildReport(
    manifest: manifest,
    records: records,
    failureLog: store.readFailures(),
    duplicateChecks: checks,
  );
  saveReport(store.directory, report.text, report.json);
  stdout.writeln(report.text);
  stdout.writeln('Saved ${store.directory.path}/report.txt and report.json');
  return report.accepted;
}

Future<void> _rerun(Map<String, String> flags, EngineIdentity identity) async {
  final from = RunStore(Directory(flags['from'] ?? _die('--from is required')));
  if (!from.exists) _die('No run in ${from.directory.path}');
  final failing = <int>{
    for (final record in from.load().records)
      if (!record.passed) record.level,
    for (final detail in from.readFailures()) detail['level'] as int,
  };
  if (failing.isEmpty) _die('${from.directory.path} has no failing levels.', 0);
  stdout.writeln('${failing.length} failing levels from ${from.directory.path}');
  await _run('run', flags, identity, forcedLevels: LevelSet(failing));
}

void _status(Map<String, String> flags, EngineIdentity identity) {
  final store = RunStore(Directory(flags['dir'] ?? _die('--dir is required')));
  final manifest = store.readManifest();
  if (manifest == null) _die('No run in ${store.directory.path}');
  final loaded = store.load();
  final total = LevelSet.parse(manifest.levels).length;
  final failed = loaded.records.where((r) => !r.passed).length;
  final fallbacks = loaded.records.where((r) => r.fallback > 0).length;
  stdout
    ..writeln('Run     ${store.directory.path}')
    ..writeln('Engine  ${manifest.identity}')
    ..writeln('Levels  ${manifest.levels}')
    ..writeln(
      'Done    ${loaded.records.length} of $total '
      '(${(100 * loaded.records.length / total).toStringAsFixed(1)}%)',
    )
    ..writeln('Failed  $failed   fallback $fallbacks')
    ..writeln(
      manifest.identity.id == identity.id
          ? 'This build matches the run.'
          : 'This build ($identity) differs from the run: it cannot resume it.',
    );
}

void _report(Map<String, String> flags) {
  final store = RunStore(Directory(flags['dir'] ?? _die('--dir is required')));
  final manifest = store.readManifest();
  if (manifest == null) _die('No run in ${store.directory.path}');
  final accepted = _writeReport(
    store,
    manifest,
    confirm: int.parse(flags['confirm-duplicates'] ?? '0'),
  );
  exit(accepted ? 0 : 1);
}

Future<void> _bench(Map<String, String> flags, EngineIdentity identity) async {
  final counts = [
    for (final part in (flags['workers'] ?? '1,4,6,8,10').split(','))
      int.parse(part.trim()),
  ];
  final first = int.parse(flags['first'] ?? '1');
  final last = int.parse(flags['last'] ?? '100000');
  final count = int.parse(flags['levels'] ?? '240');
  // Evenly spread, so easy and hard levels are both represented.
  final stride = math.max(1, (last - first + 1) ~/ count);
  final levels = [
    for (var i = 0; i < count && first + i * stride <= last; i++)
      first + i * stride,
  ];
  stdout.writeln('Throughput on ${levels.length} levels from $first to $last');
  stdout.writeln('Engine $identity');
  stdout.writeln('workers   levels/s   speed-up   per worker');
  double? base;
  for (final workers in counts) {
    final rate = await benchmarkWorkers(workers: workers, levels: levels);
    base ??= rate;
    stdout.writeln(
      '${workers.toString().padLeft(7)}   ${rate.toStringAsFixed(1).padLeft(8)}   '
      '${(rate / base).toStringAsFixed(2).padLeft(8)}x   '
      '${(rate / workers).toStringAsFixed(2).padLeft(10)}',
    );
  }
  final estimate = counts
      .map((w) => w)
      .toList(); // kept for symmetry with the table above
  assert(estimate.isNotEmpty);
  stdout.writeln(
    'A 100,000-level run takes about 100000 / rate seconds at each rate.',
  );
}

void _modes(Map<String, String> flags) {
  final problems = validateModes(
    days: int.parse(flags['daily'] ?? '120'),
    runs: int.parse(flags['attack'] ?? '40'),
  );
  for (final problem in problems) {
    stderr.writeln(problem);
  }
  stdout.writeln(
    problems.isEmpty
        ? 'Daily and Time Attack boards: all accepted.'
        : '${problems.length} problems.',
  );
  exit(problems.isEmpty ? 0 : 1);
}

void _emitSalts(Map<String, String> flags) {
  final store = RunStore(Directory(flags['dir'] ?? _die('--dir is required')));
  if (!store.exists) _die('No run in ${store.directory.path}');
  final repeated = repeatedLevels(store.load().records);
  final salts = {...levelSalts};
  for (final level in repeated) {
    salts[level] = (salts[level] ?? 0) + 1;
  }
  final entries = salts.keys.toList()..sort();
  final out = StringBuffer()
    ..writeln('/// Campaign levels whose board repeated another level\'s, as found by')
    ..writeln('/// `tool/validate_catalogue.dart`, mapped to the salt that gives them a')
    ..writeln('/// different board. Everything else is generated with no salt.')
    ..writeln('///')
    ..writeln('/// This table is data, not a rule. Regenerate it with')
    ..writeln('/// `validate_catalogue emit-salts` whenever the engine changes, then check')
    ..writeln('/// the whole catalogue again. Levels beyond the validated range never need')
    ..writeln('/// an entry: they are generated directly from their number.')
    ..writeln('const levelSalts = <int, int>{');
  for (final level in entries) {
    out.writeln('  $level: ${salts[level]},');
  }
  out.writeln('};');
  final path = flags['out'] ?? 'lib/logic/engine/level_salts.dart';
  File(path).writeAsStringSync(out.toString());
  stdout.writeln(
    '${repeated.length} repeated levels: wrote ${entries.length} salts to $path.\n'
    'Salts change the engine sources, so validate the whole catalogue again.',
  );
}

// Keeps the JSON codec import used by tools that read reports.
String prettyJson(Object? value) => const JsonEncoder.withIndent('  ').convert(value);
