import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/game_state.dart';

import '../support/fixtures.dart';

class _PausedStorage extends MemoryStorage {
  Completer<void>? gate;
  bool failNext = false;

  @override
  Future<void> save(String snapshot) async {
    if (gate case final gate?) await gate.future;
    if (failNext) {
      failNext = false;
      throw StateError('Simulated completion write failure');
    }
    await super.save(snapshot);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'failed campaign save can retry the completed route exactly once',
    () async {
      final storage = _PausedStorage();
      final model = journeyModel(storage, {})..setHaptics(false);
      addTearDown(model.dispose);
      const id = PuzzleId.level(1);
      await model.open(id);
      await model.flush();
      final before = model.coinBalance;
      storage.gate = Completer<void>();
      storage.failNext = true;
      complete(model);
      expect(model.completionSaving, isTrue);
      expect(model.completionSaved, isFalse);
      expect(await model.retryCompletionSave(), isFalse);
      final lifecycleWrite = model.flush();
      storage.gate!.complete();
      expect(await lifecycleWrite, isTrue);
      final afterFailure = journeyModel(storage, await storage.load());
      addTearDown(afterFailure.dispose);
      expect(afterFailure.result(id), isNull);
      expect(afterFailure.coinBalance, before);
      expect(model.completionSaving, isFalse);
      expect(model.completionSaved, isFalse);
      expect(model.result(id), isNull);
      expect(model.highestUnlocked, 1);
      expect(model.coinBalance, before);
      expect(model.complete, isTrue);
      expect(await model.retryCompletionSave(), isTrue);
      expect(model.completionSaved, isTrue);
      expect(model.highestUnlocked, 2);
      expect(model.coinBalance, greaterThan(before));
      expect(await model.retryCompletionSave(), isFalse);
      final restored = journeyModel(storage, await storage.load());
      addTearDown(restored.dispose);
      expect(restored.result(id), model.result(id));
      expect(restored.coinBalance, model.coinBalance);
    },
  );

  test('failed tutorial save leaves campaign and rewards untouched', () async {
    final storage = MemoryStorage()..fail = true;
    final model = journeyModel(storage, {})..setHaptics(false);
    addTearDown(model.dispose);
    final before = model.coinBalance;
    expect(await model.completeLevelOneFromDemo(), isFalse);
    expect(model.result(const PuzzleId.level(1)), isNull);
    expect(model.coinBalance, before);
    expect(model.highestUnlocked, 1);
    storage.fail = false;
    expect(await model.completeLevelOneFromDemo(), isTrue);
    final balance = model.coinBalance;
    expect(balance, greaterThan(before));
    expect(await model.completeLevelOneFromDemo(), isTrue);
    expect(model.coinBalance, balance);
  });
}
