import 'dart:io';
import 'dart:math' as math;

import 'catalogue/identity.dart';
import 'catalogue/modes.dart';
import 'catalogue/production/cli.dart';
import 'catalogue/report.dart';
import 'catalogue/runner.dart';
import 'catalogue/store.dart';

const _usage = '''
Produces and verifies the campaign catalogue: pre-generated, certified levels
in signed binary packs. See https://tabletop-games.github.io/Pathwise/catalogue/catalogue-production/.

Produce (a directory holds accepted levels, resumable and extendable)
  validate_catalogue produce --dir DIR --levels 1-10000 [--workers N]
                             [--budget 200] [--channel production|development]
                             [--pack-size 10000] [--band-window] [--no-play]
  validate_catalogue resume  --dir DIR [--workers N] [--budget N]
  validate_catalogue retry   --dir DIR [--levels A-B] [--budget 400]
  validate_catalogue stop    --dir DIR
  validate_catalogue status  --dir DIR
  validate_catalogue inspect --dir DIR (--level N | --unresolved)
  validate_catalogue explain --level N [--candidates 200] [--band-window]
  validate_catalogue bench   [--workers 1,4,6,8,10] [--levels 240]
                             [--first 1] [--last 100000]

Package
  validate_catalogue export  --dir DIR --out PACKS [--catalogue-version N]
                             [--package-prefix @tabletop-games/pathwise-pack]
                             [--tag catalogue-v<N>]
                             [--allow-short]
  validate_catalogue keygen  --out KEYDIR --key-id ID
  validate_catalogue sign    --manifest PACKS --key KEYDIR/signing.key
                             --key-id ID
  validate_catalogue verify-packs --packs PACKS (--pub FILE | --config FILE)
                             [--production] [--recertify-every N]
  validate_catalogue reproduce --packs PACKS --level N
  validate_catalogue sizes   --packs PACKS
  validate_catalogue publish-prepare --packs PACKS --out DIR
                             [--repo Tabletop-Games/Pathwise] [--license FILE]
                             [--manifest-package @tabletop-games/pathwise-catalogue]
  validate_catalogue bundle  --packs PACKS --pub FILE
                             [--repo Tabletop-Games/Pathwise]
                             [--manifest-package @tabletop-games/pathwise-catalogue]
                             [--assets assets/catalogue] [--pack-numbers 1]
  validate_catalogue check-release [--assets assets/catalogue]

Audit the run-time generator (not the catalogue)
  validate_catalogue audit        --dir DIR [--levels 1-1000] [--workers N]
  validate_catalogue audit-resume --dir DIR [--workers N]
  validate_catalogue audit-status --dir DIR
  validate_catalogue audit-stop   --dir DIR
  validate_catalogue audit-report --dir DIR [--confirm-duplicates N]
  validate_catalogue modes   [--daily 120] [--attack 40]

Exit codes: 0 done, 1 problems found (unresolved levels, failed checks),
2 bad usage, 3 stopped before finishing (resume with `resume`).''';

Map<String, String> _flags(List<String> args) {
  final flags = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) throw FormatException('Unexpected "$arg"');
    final name = arg.substring(2);
    if (const {
      'no-play',
      'restart',
      'print-fingerprints',
      'band-window',
      'production',
      'unresolved',
      'allow-short',
    }.contains(name)) {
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
    final allowed = switch (command) {
      'export' => const {
        'dir',
        'out',
        'catalogue-version',
        'package-prefix',
        'tag',
        'allow-short',
      },
      'publish-prepare' => const {
        'packs',
        'out',
        'repo',
        'manifest-package',
        'license',
      },
      'bundle' => const {
        'packs',
        'pub',
        'repo',
        'manifest-package',
        'assets',
        'pack-numbers',
      },
      _ => null,
    };
    if (allowed != null) {
      for (final name in flags.keys) {
        if (!allowed.contains(name)) {
          throw FormatException('Unknown option --$name for $command');
        }
      }
    }
  } on FormatException catch (error) {
    _die('${error.message}\n$_usage');
  }
  final identity = engineIdentity();

  try {
    switch (command) {
      case 'produce':
        exit(await produceCommand(flags, identity));
      case 'resume':
        exit(await produceCommand(flags, identity, resume: true));
      case 'retry':
        exit(await produceCommand(flags, identity, retry: true));
      case 'stop':
        final stopDir = Directory(flags['dir'] ?? _die('--dir is required'));
        if (!File('${stopDir.path}/production.json').existsSync()) {
          _die('No production run in ${stopDir.path}');
        }
        File('${stopDir.path}/STOP').writeAsStringSync('stop');
        stdout.writeln(
          'Stop requested. The run finishes the candidates in flight.',
        );
      case 'status':
        exit(statusCommand(flags, identity));
      case 'inspect':
        exit(inspectCommand(flags));
      case 'bench':
        exit(await benchCommand(flags, identity));
      case 'explain':
        exit(explainCommand(flags));
      case 'export':
        exit(exportCommand(flags));
      case 'keygen':
        exit(keygenCommand(flags));
      case 'sign':
        exit(signCommand(flags));
      case 'verify-packs':
        exit(verifyCommand(flags));
      case 'reproduce':
        exit(reproduceCommand(flags, identity));
      case 'sizes':
        exit(sizesCommand(flags));
      case 'publish-prepare':
        exit(publishCommand(flags));
      case 'bundle':
        exit(bundleCommand(flags));
      case 'check-release':
        exit(checkReleaseCommand(flags));
      case 'audit':
        await _run('run', flags, identity);
      case 'audit-resume':
        await _run('resume', flags, identity);
      case 'audit-rerun':
        await _rerun(flags, identity);
      case 'audit-status':
        _status(flags, identity);
      case 'audit-stop':
        final store = RunStore(
          Directory(flags['dir'] ?? _die('--dir is required')),
        );
        if (!store.exists) _die('No run in ${store.directory.path}');
        store.stopFile.writeAsStringSync('stop');
        stdout.writeln(
          'Stop requested. The run finishes its chunks in flight.',
        );
      case 'audit-report':
        _report(flags);
      case 'modes':
        _modes(flags);
      default:
        _die('Unknown command "$command"\n$_usage');
    }
  } on UsageError catch (error) {
    _die(error.message);
  } on FormatException catch (error) {
    _die(error.message);
  } on StateError catch (error) {
    _die(error.message, 1);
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
    verifyEvery: int.parse(
      flags['verify-every'] ?? '${existing?.verifyEvery ?? 25}',
    ),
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
    stdout.writeln(
      'Stopped. Continue with: validate_catalogue resume --dir $dir',
    );
    exit(3);
  }
  final accepted = _writeReport(store, manifest, confirm: 0);
  exit(accepted ? 0 : 1);
}

bool _writeReport(
  RunStore store,
  RunManifest manifest, {
  required int confirm,
}) {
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
  stdout.writeln(
    '${failing.length} failing levels from ${from.directory.path}',
  );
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
