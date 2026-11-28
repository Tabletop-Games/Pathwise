import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_service.dart';

VerifiedPuzzle fake(PuzzleSpec spec) =>
    VerifiedPuzzle(Puzzle(2, [0, 1]), [0, 2, 3, 1]);

PuzzleSpec specFor(int level) => campaignSpec(level);

class Held {
  final specs = <String>[];
  final completers = <String, Completer<VerifiedPuzzle>>{};
  final tokens = <String, CancelToken>{};

  Future<VerifiedPuzzle> build(PuzzleSpec spec, CancelToken token) {
    specs.add(spec.id);
    tokens[spec.id] = token;
    return (completers[spec.id] = Completer<VerifiedPuzzle>()).future;
  }

  void finish(int level) =>
      completers['campaign/$level']!.complete(fake(specFor(level)));
}

void main() {
  test('boards are built once and then served from memory', () async {
    final held = Held();
    final service = PuzzleService(builder: held.build);
    final first = service.load(specFor(1));
    held.finish(1);
    final board = await first;
    expect(await service.load(specFor(1)), same(board));
    expect(service.builds, 1);
    expect(service.has(specFor(1)), isTrue);
  });

  test('concurrent requests for one spec share a single build', () async {
    final held = Held();
    final service = PuzzleService(builder: held.build);
    final a = service.load(specFor(2));
    final b = service.load(specFor(2));
    held.finish(2);
    expect(await a, same(await b));
    expect(held.specs, ['campaign/2']);
  });

  test(
    'the cache is bounded and evicts the least recently used board',
    () async {
      final service = PuzzleService(
        capacity: 2,
        builder: (spec, token) async => fake(spec),
      );
      await service.load(specFor(1));
      await service.load(specFor(2));
      await service.load(specFor(1));
      await service.load(specFor(3));
      expect(service.cached, 2);
      expect(service.has(specFor(1)), isTrue);
      expect(service.has(specFor(2)), isFalse);
      expect(service.has(specFor(3)), isTrue);
    },
  );

  test('only one prefetch runs and a load never waits behind it', () async {
    final held = Held();
    final service = PuzzleService(builder: held.build);
    service
      ..prefetch(specFor(5))
      ..prefetch(specFor(6))
      ..prefetch(specFor(5));
    expect(held.specs, ['campaign/5']);
    final loaded = service.load(specFor(9));
    expect(held.specs, ['campaign/5', 'campaign/9']);
    held.finish(9);
    await loaded;
    held.finish(5);
    await Future<void>.delayed(Duration.zero);
    expect(held.specs, ['campaign/5', 'campaign/9', 'campaign/6']);
    held.finish(6);
    await Future<void>.delayed(Duration.zero);
    expect(service.has(specFor(5)), isTrue);
    expect(service.has(specFor(6)), isTrue);
  });

  test(
    'retain cancels unwanted prefetches but never a build someone awaits',
    () async {
      final held = Held();
      final service = PuzzleService(builder: held.build);
      service.prefetch(specFor(5));
      final wanted = service.load(specFor(7));
      service.retain([specFor(8)]);
      expect(held.tokens['campaign/5']!.cancelled, isTrue);
      expect(held.tokens['campaign/7']!.cancelled, isFalse);
      held.finish(7);
      await wanted;
    },
  );

  test('a prefetch that becomes wanted is promoted, not rebuilt', () async {
    final held = Held();
    final service = PuzzleService(builder: held.build);
    service.prefetch(specFor(5));
    final loaded = service.load(specFor(5));
    service.retain(const []);
    expect(held.tokens['campaign/5']!.cancelled, isFalse);
    held.finish(5);
    await loaded;
    expect(service.builds, 1);
  });

  test('a failed build is reported and can be retried', () async {
    var attempts = 0;
    final service = PuzzleService(
      builder: (spec, token) async {
        attempts++;
        if (attempts == 1) throw StateError('no');
        return fake(spec);
      },
    );
    await expectLater(service.load(specFor(1)), throwsStateError);
    expect(service.running, 0);
    await service.load(specFor(1));
    expect(attempts, 2);
  });

  test('the real isolate builds the same board as the generator', () async {
    final service = PuzzleService();
    final spec = specFor(14);
    final built = await service.load(spec);
    final direct = generatePuzzle(spec);
    expect(built.puzzle.checkpoints, direct.puzzle.checkpoints);
    expect(built.solution, direct.solution);
    expect(built.profile!.difficulty, direct.profile!.difficulty);
  });

  test('a real build can be cancelled', () async {
    final service = PuzzleService();
    final spec = specFor(400);
    service.prefetch(spec);
    service.retain(const []);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(service.running, 0);
    expect(service.has(spec), isFalse);
  });
}
