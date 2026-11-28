import 'dart:convert';
import 'dart:io';

import '../../lib/logic/engine/fingerprint.dart';
import '../../lib/logic/engine/schedule.dart';
import '../../lib/logic/puzzle_generator.dart';
import 'check.dart';
import 'store.dart';

const bandNames = [
  'beginner',
  'easy',
  'intermediate',
  'advanced',
  'expert',
  'master',
];
const archetypeNames = [
  'openOrder',
  'corridors',
  'chambers',
  'bottleneck',
  'interlock',
  'directional',
  'keyed',
  'wormhole',
  'mixed',
];

/// One acceptance criterion and how many levels broke it.
final class Criterion {
  Criterion(this.name, this.violations, this.examples);
  final String name;
  final int violations;
  final List<int> examples;
  bool get met => violations == 0;
}

/// Repeated boards, grouped: every level after the first in a group repeats it.
final class DuplicateGroup {
  DuplicateGroup(this.levels, this.exact);
  final List<int> levels;
  final bool exact;
}

List<DuplicateGroup> findDuplicates(List<LevelRecord> records) {
  final groups = <int, List<LevelRecord>>{};
  for (final record in records) {
    if (record.canonical == 0) continue;
    groups.putIfAbsent(record.canonical, () => []).add(record);
  }
  final out = <DuplicateGroup>[];
  for (final group in groups.values) {
    if (group.length < 2) continue;
    group.sort((a, b) => a.level.compareTo(b.level));
    out.add(
      DuplicateGroup([
        for (final r in group) r.level,
      ], group.skip(1).every((r) => r.raw == group.first.raw)),
    );
  }
  out.sort((a, b) => a.levels.first.compareTo(b.levels.first));
  return out;
}

/// Regenerates two levels and compares the boards themselves, to rule out a
/// hash collision. Returns `exact`, `symmetric` or `different`.
String confirmDuplicate(int a, int b) {
  final first = generatePuzzle(campaignSpec(a)).puzzle;
  final second = generatePuzzle(campaignSpec(b)).puzzle;
  if (canonicalBoard(first) != canonicalBoard(second)) return 'different';
  return rawBoard(first) == rawBoard(second) ? 'exact' : 'symmetric';
}

/// Percentile of a sorted list.
int percentile(List<int> sorted, double p) => sorted.isEmpty
    ? 0
    : sorted[(sorted.length * p).floor().clamp(0, sorted.length - 1)];

String _row(String label, List<LevelRecord> group) {
  final times = [for (final r in group) r.ms]..sort();
  final fallbacks = group.where((r) => r.fallback > 0).length;
  final failed = group.where((r) => !r.passed).length;
  return '${label.padRight(24)} ${group.length.toString().padLeft(7)} '
      '${percentile(times, .5).toString().padLeft(7)} '
      '${percentile(times, .9).toString().padLeft(7)} '
      '${percentile(times, .95).toString().padLeft(7)} '
      '${percentile(times, .99).toString().padLeft(7)} '
      '${(times.isEmpty ? 0 : times.last).toString().padLeft(8)} '
      '${failed.toString().padLeft(7)} ${fallbacks.toString().padLeft(8)}';
}

/// Builds the full text report and its JSON twin.
({String text, Map<String, Object?> json, bool accepted}) buildReport({
  required RunManifest manifest,
  required List<LevelRecord> records,
  required List<Map<String, dynamic>> failureLog,
  List<String> duplicateChecks = const [],
}) {
  final latest = <int, LevelRecord>{};
  for (final record in records) {
    latest[record.level] = record;
  }
  final all = latest.values.toList()
    ..sort((a, b) => a.level.compareTo(b.level));
  final duplicates = findDuplicates(all);
  final repeats = {for (final group in duplicates) ...group.levels.skip(1)};
  final nondeterministic = {
    for (final f in failureLog)
      if (f['kind'] == 'nondeterministic') f['level'] as int,
  };

  Criterion count(String name, bool Function(LevelRecord) bad) {
    final hits = all.where(bad).toList();
    return Criterion(name, hits.length, [
      for (final r in hits.take(8)) r.level,
    ]);
  }

  bool has(LevelRecord r, List<String> names) => r.failures.any(names.contains);
  final criteria = [
    count('generated without error', (r) => has(r, ['generation_error'])),
    count('a profile on every board', (r) => has(r, ['missing_profile'])),
    count('exactly one solution', (r) => has(r, ['not_unique'])),
    count(
      'solved by logic without guessing',
      (r) => has(r, ['not_logic_solvable']),
    ),
    count(
      'requested mechanics, archetype and size',
      (r) =>
          has(r, ['mechanics_mismatch', 'archetype_mismatch', 'size_mismatch']),
    ),
    count(
      'inside the requested difficulty window',
      (r) => has(r, ['difficulty_out_of_band']),
    ),
    count('no redundant wall, ice or gate', (r) => has(r, ['redundant_part'])),
    count('no difficulty fallback', (r) => has(r, ['fallback'])),
    count('no emergency fallback', (r) => has(r, ['emergency_fallback'])),
    count(
      'route and hints play through',
      (r) => has(r, ['route_rejected', 'hint_failed']),
    ),
    Criterion(
      'no repeated board (exact or symmetric)',
      repeats.length,
      repeats.take(8).toList(),
    ),
    Criterion(
      'same board when regenerated',
      nondeterministic.length,
      nondeterministic.take(8).toList(),
    ),
  ];
  final accepted = criteria.every((c) => c.met);

  final out = StringBuffer();
  final identity = manifest.identity;
  out
    ..writeln('Engine ${identity.toString()}')
    ..writeln('Levels ${manifest.levels}  ·  ${all.length} validated')
    ..writeln()
    ..writeln('ACCEPTANCE: ${accepted ? 'MET' : 'NOT MET'}');
  for (final c in criteria) {
    out.writeln(
      '  ${c.met ? 'ok  ' : 'FAIL'} ${c.name.padRight(46)} ${c.violations}'
      '${c.examples.isEmpty ? '' : '   e.g. levels ${c.examples.join(', ')}'}',
    );
  }
  final variants = all.where((r) => r.variant > 0).length;
  final exact = all.where((r) => r.bandExact).length;
  final checked = manifest.verifyEvery > 0
      ? all.where((r) => r.level % manifest.verifyEvery == 0).length
      : 0;
  out
    ..writeln()
    ..writeln(
      'Boards built with another structure than requested (same band and '
      'mechanics): $variants (${all.isEmpty ? 0 : (100 * variants / all.length).toStringAsFixed(2)}%)',
    )
    ..writeln(
      'Measured band equals requested band: $exact of ${all.length} '
      '(${all.isEmpty ? 0 : (100 * exact / all.length).toStringAsFixed(1)}%)',
    )
    ..writeln('Regenerated by a second worker: $checked levels')
    ..writeln(
      'Repeated boards: ${duplicates.length} groups, '
      '${duplicates.where((g) => g.exact).length} exact, '
      '${duplicates.where((g) => !g.exact).length} rotated or reflected',
    );
  for (final group in duplicates.take(20)) {
    out.writeln(
      '  ${group.exact ? 'exact    ' : 'symmetric'} levels ${group.levels.join(' = ')}',
    );
  }
  for (final line in duplicateChecks) {
    out.writeln('  confirmed: $line');
  }

  final times = [for (final r in all) r.ms]..sort();
  out
    ..writeln()
    ..writeln(
      'Generation latency, milliseconds (one core): median ${percentile(times, .5)}, '
      'p90 ${percentile(times, .9)}, p95 ${percentile(times, .95)}, '
      'p99 ${percentile(times, .99)}, p99.9 ${percentile(times, .999)}, '
      'max ${times.isEmpty ? 0 : times.last}',
    )
    ..writeln()
    ..writeln(
      '${'group'.padRight(24)} ${'levels'.padLeft(7)} ${'p50'.padLeft(7)} '
      '${'p90'.padLeft(7)} ${'p95'.padLeft(7)} ${'p99'.padLeft(7)} '
      '${'max'.padLeft(8)} ${'failed'.padLeft(7)} ${'fallback'.padLeft(8)}',
    );
  Map<String, List<LevelRecord>> by(String Function(LevelRecord) key) {
    final map = <String, List<LevelRecord>>{};
    for (final r in all) {
      map.putIfAbsent(key(r), () => []).add(r);
    }
    return map;
  }

  void table(String title, Map<String, List<LevelRecord>> groups) {
    out
      ..writeln('-- $title (as requested)')
      ..writeln(_row('all', all));
    final keys = groups.keys.toList()..sort();
    for (final key in keys) {
      out.writeln(_row(key, groups[key]!));
    }
  }

  table(
    'difficulty',
    by((r) => '${r.requestedBand}-${bandNames[r.requestedBand]}'),
  );
  table('board size', by((r) => '${r.requestedSize}x${r.requestedSize}'));
  table('archetype', by((r) => archetypeNames[r.requestedArchetype]));
  table('mechanics', by((r) => mechanicName(r.requestedMechanics)));

  final failing = all.where((r) => !r.passed).toList();
  final bySpec = <String, List<LevelRecord>>{};
  for (final r in failing) {
    bySpec
        .putIfAbsent(
          '${bandNames[r.requestedBand]} ${archetypeNames[r.requestedArchetype]} '
          '${r.requestedSize}x${r.requestedSize} ${mechanicName(r.requestedMechanics)}',
          () => [],
        )
        .add(r);
  }
  if (bySpec.isNotEmpty) {
    out
      ..writeln()
      ..writeln('Failing requests, most common first:');
    final specs = bySpec.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    for (final entry in specs.take(25)) {
      final totalForSpec = all
          .where(
            (r) =>
                '${bandNames[r.requestedBand]} ${archetypeNames[r.requestedArchetype]} '
                    '${r.requestedSize}x${r.requestedSize} ${mechanicName(r.requestedMechanics)}' ==
                entry.key,
          )
          .length;
      out.writeln(
        '  ${entry.key.padRight(44)} ${entry.value.length}/$totalForSpec  '
        'e.g. levels ${entry.value.take(5).map((r) => r.level).join(', ')}',
      );
    }
  }
  final slowest = [...all]..sort((a, b) => b.ms.compareTo(a.ms));
  out
    ..writeln()
    ..writeln('Slowest levels:');
  for (final r in slowest.take(10)) {
    out.writeln(
      '  level ${r.level}: ${r.ms} ms, ${r.attempts} attempts, '
      '${bandNames[r.requestedBand]} ${archetypeNames[r.requestedArchetype]} '
      '${r.requestedSize}x${r.requestedSize}',
    );
  }

  final json = <String, Object?>{
    'engine': identity.toJson(),
    'levels': manifest.levels,
    'validated': all.length,
    'accepted': accepted,
    'criteria': [
      for (final c in criteria)
        {'name': c.name, 'violations': c.violations, 'examples': c.examples},
    ],
    'variants': variants,
    'bandExact': exact,
    'duplicateGroups': [
      for (final g in duplicates) {'levels': g.levels, 'exact': g.exact},
    ],
    'latencyMs': {
      'p50': percentile(times, .5),
      'p90': percentile(times, .9),
      'p95': percentile(times, .95),
      'p99': percentile(times, .99),
      'max': times.isEmpty ? 0 : times.last,
    },
  };
  return (text: out.toString(), json: json, accepted: accepted);
}

/// Writes `report.txt` and `report.json` into [directory].
void saveReport(Directory directory, String text, Map<String, Object?> json) {
  File('${directory.path}/report.txt').writeAsStringSync(text);
  File('${directory.path}/report.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json));
}

/// Levels whose boards repeat an earlier level's, ready for `emit-salts`.
List<int> repeatedLevels(List<LevelRecord> records) => [
  for (final group in findDuplicates(records)) ...group.levels.skip(1),
];
