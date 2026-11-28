import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_profile.dart';
import 'package:pathwise/model/game_state.dart';

String shape(PuzzleSpec s) =>
    '${s.archetype.name}/${s.size}/${s.walls}${s.ice}${s.gate}${s.portal}';

void main() {
  test('specs are pure functions of the level number', () {
    for (final level in [1, 21, 99, 1000, 12345, 1000000]) {
      expect(campaignSpec(level), campaignSpec(level));
      expect(campaignSpec(level).seed, campaignSpec(level).seed);
    }
    expect(campaignSpec(7).seed, isNot(campaignSpec(8).seed));
  });

  test('the first levels are open boards; each mechanic arrives alone', () {
    for (var level = 1; level < wallsIntro; level++) {
      final spec = campaignSpec(level);
      expect(spec.mechanicCount, 0, reason: 'level $level');
      expect(spec.size, lessThanOrEqualTo(5));
    }
    final intros = {
      wallsIntro: (true, false, false, false),
      iceIntro: (false, true, false, false),
      gateIntro: (false, false, true, false),
      portalIntro: (false, false, false, true),
    };
    for (final entry in intros.entries) {
      final spec = campaignSpec(entry.key);
      expect((spec.walls, spec.ice, spec.gate, spec.portal), entry.value);
      expect(spec.size, 5);
      expect(spec.style, CheckpointStyle.guided);
    }
    // Nothing shows up before its introduction.
    for (var level = 1; level < gateIntro; level++) {
      expect(campaignSpec(level).gate, isFalse, reason: 'level $level');
    }
    for (var level = 1; level < portalIntro; level++) {
      expect(campaignSpec(level).portal, isFalse, reason: 'level $level');
    }
    for (var level = 1; level < iceIntro; level++) {
      expect(campaignSpec(level).ice, isFalse, reason: 'level $level');
    }
  });

  test('a mechanic is practised alone before it is combined', () {
    for (
      var level = iceIntro + 1;
      level <= iceIntro + practiceLevels;
      level++
    ) {
      final spec = campaignSpec(level);
      expect(spec.ice, isTrue, reason: 'level $level');
      expect(spec.mechanicCount, 1, reason: 'level $level');
    }
    for (var level = 1; level < comboStart; level++) {
      expect(
        campaignSpec(level).mechanicCount,
        lessThanOrEqualTo(2),
        reason: 'level $level',
      );
    }
    final combined = [
      for (var level = comboStart; level < comboStart + 200; level++)
        campaignSpec(level),
    ].where((spec) => spec.mechanicCount >= 2);
    expect(combined.length, greaterThan(20));
  });

  test('difficulty rises overall and comes in waves', () {
    double mean(int start) =>
        [
          for (var level = start; level < start + 60; level++)
            campaignSpec(level).band.index,
        ].reduce((a, b) => a + b) /
        60;
    expect(mean(1), lessThan(mean(150)));
    expect(mean(150), lessThan(mean(500)));
    // Late levels hold steady rather than climbing without limit.
    expect((mean(10000) - mean(2000)).abs(), lessThan(0.5));
    final late = [
      for (var level = 2000; level < 2400; level++) campaignSpec(level).band,
    ];
    final counts = {
      for (final band in DifficultyBand.values)
        band: late.where((b) => b == band).length,
    };
    expect(counts[DifficultyBand.master]!, lessThan(late.length * 0.25));
    expect(counts[DifficultyBand.advanced]!, greaterThan(late.length * 0.15));
    expect(counts[DifficultyBand.expert]!, greaterThan(late.length * 0.2));
    // Easier boards keep coming back.
    expect(
      late.where((b) => b.index <= DifficultyBand.intermediate.index).length,
      greaterThan(late.length * 0.05),
    );
  });

  test('late levels stay varied: no long runs, many structures', () {
    final specs = [
      for (var level = 3000; level < 3300; level++) campaignSpec(level),
    ];
    final shapes = specs.map(shape).toSet();
    expect(shapes.length, greaterThan(20));
    var run = 1;
    var longest = 1;
    for (var i = 1; i < specs.length; i++) {
      run = shape(specs[i]) == shape(specs[i - 1]) ? run + 1 : 1;
      if (run > longest) longest = run;
    }
    expect(longest, lessThanOrEqualTo(4));
    expect(
      specs.map((s) => s.archetype).toSet().length,
      greaterThanOrEqualTo(6),
    );
    expect(specs.map((s) => s.size).toSet(), containsAll([5, 6, 7]));
    for (final s in specs) {
      expect(s.size, inInclusiveRange(4, 7));
    }
  });

  test('size follows difficulty but small boards can still be hard', () {
    final hardSmall =
        [for (var level = 200; level < 1200; level++) campaignSpec(level)]
            .where(
              (s) =>
                  s.size <= 5 && s.band.index >= DifficultyBand.advanced.index,
            );
    expect(hardSmall, isNotEmpty);
    expect(
      [for (var level = 1; level <= 12; level++) campaignSpec(level).size]
          .every((n) => n <= 4),
      isTrue,
    );
  });

  test('daily boards follow the calendar and use the day\'s theme', () {
    final themes = <String>{};
    for (var day = 1; day <= 14; day++) {
      final key = dayKey(DateTime(2026, 12, day));
      final warmUp1 = dailySpec(key, 1);
      final warmUp2 = dailySpec(key, 2);
      final main = dailySpec(key, null);
      expect([warmUp1.size, warmUp2.size, main.size], [4, 5, 6]);
      expect(warmUp1.kind, GenerationKind.daily);
      expect(
        {
          warmUp1.ice,
          warmUp1.gate,
          warmUp1.portal,
          warmUp2.ice,
          warmUp2.gate,
          warmUp2.portal,
        },
        {false},
        reason: 'warm-up boards stay readable',
      );
      themes.add(shape(main));
      expect(dailySpec(key, null), main);
    }
    expect(themes.length, greaterThanOrEqualTo(6));
  });

  test('timed rounds grow from 4×4 to 7×7 without tutorial mechanics', () {
    final sizes = [for (var i = 0; i < 12; i++) attackSpec('run/$i', i).size];
    expect(sizes, [4, 4, 4, 5, 5, 5, 6, 6, 6, 7, 7, 7]);
    for (var i = 0; i < 40; i++) {
      final spec = attackSpec('run/$i', i);
      expect(spec.kind, GenerationKind.attack);
      expect(spec.ice || spec.gate || spec.portal, isFalse);
      expect(
        spec.band.index,
        lessThanOrEqualTo(DifficultyBand.intermediate.index),
      );
    }
  });
}
