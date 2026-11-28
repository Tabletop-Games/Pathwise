import 'dart:math' as math;

import '../puzzle_profile.dart';
import '../puzzle_random.dart';
import 'spec.dart';

/// The first campaign level of each mechanic. The mechanic appears alone
/// there, is practised for [practiceLevels] levels, and then joins the pool.
const wallsIntro = 21;
const iceIntro = 61;
const gateIntro = 101;
const portalIntro = 141;
const practiceLevels = 9;

/// From this level two or more mechanics may share a board.
const comboStart = 181;

const _wallArchetypes = [
  Archetype.corridors,
  Archetype.chambers,
  Archetype.bottleneck,
  Archetype.interlock,
];

/// Where a level sits in the long difficulty curve, from 0 to about 0.9. It
/// rises quickly at first, then levels off. The waves below keep late levels
/// moving between advanced, expert and the occasional master board.
double baseDifficulty(int level) =>
    math.min(0.56, 1 - math.exp(-(level - 1) / 400));

/// Offsets inside each block of ten levels. Difficulty comes in waves: a
/// breather every few levels and a hard one at the end of the block.
const _wave = [0.0, 0.05, 0.1, -0.04, 0.12, 0.17, 0.06, 0.2, -0.5, 0.5];

DifficultyBand _bandFor(double target) {
  if (target < 0.1) return DifficultyBand.beginner;
  if (target < 0.24) return DifficultyBand.easy;
  if (target < 0.42) return DifficultyBand.intermediate;
  if (target < 0.6) return DifficultyBand.advanced;
  if (target < 0.82) return DifficultyBand.expert;
  return DifficultyBand.master;
}

/// Board sizes at which the generator reliably reaches a band for an
/// archetype. Measured with `tool/puzzle_lab.dart grid`: below these sizes the
/// board has too little room for the band, and the generator would have to
/// relax the request.
List<int> sizesFor(DifficultyBand band, Archetype archetype) {
  final roomy =
      archetype == Archetype.corridors ||
      archetype == Archetype.chambers ||
      archetype == Archetype.interlock;
  final linked =
      archetype == Archetype.mixed || archetype == Archetype.wormhole;
  return switch (band) {
    DifficultyBand.beginner =>
      archetype == Archetype.corridors ||
              archetype == Archetype.chambers ||
              archetype == Archetype.bottleneck ||
              archetype == Archetype.interlock
          ? const [4, 5]
          : const [4],
    DifficultyBand.easy =>
      archetype == Archetype.interlock ? const [5] : const [4, 5],
    DifficultyBand.intermediate => roomy ? const [6] : const [5, 6],
    DifficultyBand.advanced =>
      roomy
          ? const [7]
          : archetype == Archetype.bottleneck || linked
          ? const [6, 7]
          : const [5, 6, 7],
    DifficultyBand.expert =>
      roomy || archetype == Archetype.bottleneck || linked
          ? const [7]
          : const [6, 7],
    DifficultyBand.master => const [7],
  };
}

/// The structures that give the same mechanics as [spec], the spec's own first.
/// Used to retry a request with another structure, at the same band and size,
/// before it is ever made easier. Only boards with walls have alternatives.
List<Archetype> archetypesFor(PuzzleSpec spec) {
  if (!spec.walls || spec.archetype == Archetype.openOrder) {
    return [spec.archetype];
  }
  return [
    spec.archetype,
    for (final archetype in [..._wallArchetypes, Archetype.mixed])
      if (archetype != spec.archetype &&
          sizesFor(spec.band, archetype).contains(spec.size))
        archetype,
  ];
}

/// The largest board a level may use, so early levels stay small.
int _sizeCap(int level) => level <= 12
    ? 4
    : level <= 30
    ? 5
    : level <= 80
    ? 6
    : 7;

/// The deterministic spec for campaign level [level].
PuzzleSpec campaignSpec(int level) {
  final rng = PuzzleRandom(puzzleSeed('pathwise-schedule/campaign/$level'));
  final block = (level - 1) % 10;
  final target = (baseDifficulty(level) + _wave[block] * 0.6).clamp(0.0, 0.95);
  var band = _bandFor(target);
  final id = 'campaign/$level';

  PuzzleSpec spec({
    required Archetype archetype,
    bool walls = false,
    bool ice = false,
    bool gate = false,
    bool portal = false,
    DifficultyBand? forced,
    int? size,
    CheckpointStyle? style,
  }) {
    var chosen = forced ?? band;
    // A gate only shows in lookahead, so its boards start at intermediate.
    // Any other mechanic needs more reasoning than an open board: the easiest
    // board that still depends on a wall, an ice cell or a portal is easy, not
    // beginner. A breather level keeps its mechanic and asks for less.
    final floor = gate
        ? DifficultyBand.intermediate
        : (walls || ice || portal)
        ? DifficultyBand.easy
        : DifficultyBand.beginner;
    if (chosen.index < floor.index) chosen = floor;
    // Walls alone reach advanced; harder boards add a second mechanic.
    final wallsOnly = walls && !ice && !gate && !portal;
    if (wallsOnly && chosen.index > DifficultyBand.advanced.index) {
      chosen = DifficultyBand.advanced;
    }
    // Early levels use small boards, so ask for a band those boards can hold.
    while (size == null &&
        chosen.index > floor.index &&
        sizesFor(chosen, archetype).first > _sizeCap(level)) {
      chosen = DifficultyBand.values[chosen.index - 1];
    }
    final options = [
      for (final option in sizesFor(chosen, archetype))
        if (option <= _sizeCap(level)) option,
    ];
    final List<int> pool = options.isEmpty ? const [4] : options;
    int cells = size ?? rng.pick<int>(pool);
    if (gate || portal || ice) cells = math.max(cells, 5);
    return PuzzleSpec(
      id: id,
      kind: GenerationKind.campaign,
      size: cells,
      band: chosen,
      archetype: archetype,
      walls: walls,
      ice: ice,
      gate: gate,
      portal: portal,
      style:
          style ??
          (block == 8 || block == 3
              ? CheckpointStyle.guided
              : block == 9
              ? CheckpointStyle.sparse
              : CheckpointStyle.standard),
    );
  }

  PuzzleSpec single(String mechanic) => switch (mechanic) {
    'walls' when band == DifficultyBand.master && level >= iceIntro => spec(
      archetype: Archetype.mixed,
      walls: true,
      ice: true,
      portal: level >= portalIntro,
    ),
    'walls' when band == DifficultyBand.expert && level >= iceIntro => spec(
      archetype: rng.pick(const [
        Archetype.chambers,
        Archetype.bottleneck,
        Archetype.bottleneck,
        Archetype.corridors,
      ]),
      walls: true,
      ice: true,
    ),
    'walls' => spec(archetype: rng.pick(_wallArchetypes), walls: true),
    'ice' => spec(archetype: Archetype.directional, ice: true),
    'gate' => spec(archetype: Archetype.keyed, gate: true),
    _ => spec(
      archetype: Archetype.wormhole,
      portal: true,
      walls: level > portalIntro + practiceLevels,
    ),
  };

  // An introduction: the mechanic alone, on a small board with plenty of
  // checkpoints, so the tutorial and the first board agree.
  if (level == wallsIntro) {
    return spec(
      archetype: Archetype.corridors,
      walls: true,
      forced: DifficultyBand.easy,
      size: 5,
      style: CheckpointStyle.guided,
    );
  }
  if (level == iceIntro) {
    return spec(
      archetype: Archetype.directional,
      ice: true,
      forced: DifficultyBand.easy,
      size: 5,
      style: CheckpointStyle.guided,
    );
  }
  if (level == gateIntro) {
    return spec(
      archetype: Archetype.keyed,
      gate: true,
      forced: DifficultyBand.easy,
      size: 5,
      style: CheckpointStyle.guided,
    );
  }
  if (level == portalIntro) {
    return spec(
      archetype: Archetype.wormhole,
      portal: true,
      forced: DifficultyBand.easy,
      size: 5,
      style: CheckpointStyle.guided,
    );
  }

  if (level < wallsIntro) {
    // Open boards: checkpoint order and parity.
    if (level <= 6) band = DifficultyBand.beginner;
    return spec(archetype: Archetype.openOrder);
  }

  // Mechanics unlocked so far, in the order they were introduced.
  final unlocked = <String>[
    if (level >= wallsIntro) 'walls',
    if (level >= iceIntro) 'ice',
    if (level >= gateIntro) 'gate',
    if (level >= portalIntro) 'portal',
  ];
  // A mechanic is practised alone for a while after it arrives.
  for (final entry in const [
    ('portal', portalIntro),
    ('gate', gateIntro),
    ('ice', iceIntro),
    ('walls', wallsIntro),
  ]) {
    if (level > entry.$2 && level <= entry.$2 + practiceLevels) {
      return single(entry.$1);
    }
  }

  // After the introductions: a mix of single mechanics and combinations.
  final roll = rng.nextInt(100);
  final allowCombos = level >= comboStart;
  final comboChance = level >= 261 ? 55 : 35;
  if (roll < 12 && level > 40) {
    return spec(archetype: Archetype.openOrder);
  }
  if (!allowCombos || roll >= 12 + comboChance) {
    return single(rng.pick(unlocked));
  }
  final pool = [...unlocked];
  rng.shuffle(pool);
  final count = level >= 261 && rng.chance(30) ? 3 : 2;
  final chosen = pool.take(math.min(count, pool.length)).toSet();
  return spec(
    archetype:
        chosen.contains('walls') &&
            band.index <= DifficultyBand.expert.index &&
            rng.chance(60)
        ? rng.pick(const [
            Archetype.chambers,
            Archetype.bottleneck,
            Archetype.corridors,
          ])
        : Archetype.mixed,
    walls: chosen.contains('walls'),
    ice: chosen.contains('ice'),
    gate: chosen.contains('gate'),
    portal: chosen.contains('portal'),
  );
}

int _dayNumber(String day) {
  final parts = day.split('-');
  final date = DateTime.utc(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
  return date.difference(DateTime.utc(2025)).inDays;
}

/// The deterministic spec for a Daily Challenge board. [checkpoint] is 1 or 2
/// for the warm-up boards and null for the daily board itself.
///
/// The warm-ups stay open or wall-only so they read at a glance. The daily
/// board carries the day's theme, which cycles through every mechanic.
PuzzleSpec dailySpec(String day, int? checkpoint) {
  final number = _dayNumber(day);
  final id = checkpoint == null ? 'daily/$day' : 'daily/$day/$checkpoint';
  PuzzleSpec make({
    required int size,
    required DifficultyBand band,
    required Archetype archetype,
    bool walls = false,
    bool ice = false,
    bool gate = false,
    bool portal = false,
    CheckpointStyle style = CheckpointStyle.standard,
  }) => PuzzleSpec(
    id: id,
    kind: GenerationKind.daily,
    size: size,
    band: band,
    archetype: archetype,
    walls: walls,
    ice: ice,
    gate: gate,
    portal: portal,
    style: style,
  );

  if (checkpoint == 1) {
    return make(
      size: 4,
      band: DifficultyBand.easy,
      archetype: Archetype.openOrder,
      style: CheckpointStyle.guided,
    );
  }
  if (checkpoint != null) {
    if (number.isEven) {
      return make(
        size: 5,
        band: DifficultyBand.easy,
        archetype: const [
          Archetype.corridors,
          Archetype.bottleneck,
          Archetype.chambers,
        ][number ~/ 2 % 3],
        walls: true,
        style: CheckpointStyle.guided,
      );
    }
    return make(
      size: 5,
      band: DifficultyBand.intermediate,
      archetype: Archetype.openOrder,
    );
  }
  return switch (number % 7) {
    0 => make(
      size: 6,
      band: DifficultyBand.intermediate,
      archetype: Archetype.corridors,
      walls: true,
    ),
    1 => make(
      size: 6,
      band: DifficultyBand.intermediate,
      archetype: Archetype.chambers,
      walls: true,
    ),
    2 => make(
      size: 6,
      band: DifficultyBand.advanced,
      archetype: Archetype.directional,
      ice: true,
    ),
    3 => make(
      size: 6,
      band: DifficultyBand.advanced,
      archetype: Archetype.keyed,
      gate: true,
    ),
    4 => make(
      size: 6,
      band: DifficultyBand.advanced,
      archetype: Archetype.wormhole,
      portal: true,
    ),
    5 => make(
      size: 6,
      band: DifficultyBand.advanced,
      archetype: Archetype.bottleneck,
      walls: true,
    ),
    _ => make(
      size: 6,
      band: DifficultyBand.advanced,
      archetype: Archetype.mixed,
      walls: true,
      ice: true,
    ),
  };
}

/// The deterministic spec for Time Attack board [index] of a run.
///
/// Time Attack favours quick reading: open boards and a few simple walls,
/// short deductions, and no mechanics that need a tutorial.
PuzzleSpec attackSpec(String key, int index) {
  final size = (4 + index ~/ 3).clamp(4, 7);
  final layout = index < 3 ? 2 : index % 3;
  final style = switch (layout) {
    0 => CheckpointStyle.guided,
    1 => CheckpointStyle.sparse,
    _ => CheckpointStyle.standard,
  };
  final band = size <= 4
      ? DifficultyBand.beginner
      : size == 5
      ? DifficultyBand.easy
      : DifficultyBand.intermediate;
  final walls = index >= 3 && index.isEven;
  return PuzzleSpec(
    id: 'attack/$key',
    kind: GenerationKind.attack,
    size: size,
    band: band,
    archetype: walls ? Archetype.corridors : Archetype.openOrder,
    walls: walls,
    style: style,
  );
}
