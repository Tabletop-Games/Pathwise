import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/social_sharing.dart';
import 'package:pathwise/model/app_model.dart';

import '../support/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'policy links open the HTTPS page without sharing player data',
    () async {
      const service = ShareDestinationService();
      const channel = MethodChannel('com.shenmareparas.pathwise/share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await service.openWebPage(Uri.parse('file:///private')), isFalse);
      expect(
        await service.openWebPage(Uri.parse('https://user@example.test')),
        isFalse,
      );
      expect(calls, isEmpty);
      final policy = Uri.https('example.test', '/privacy');
      expect(await service.openWebPage(policy), isTrue);
      expect(calls.single.method, 'web');
      expect(calls.single.arguments, {'content': policy.toString()});
    },
  );
  final daily = ShareResult.daily(
    '2026-11-23',
    time: const Duration(seconds: 102),
    hints: 2,
    newBest: false,
  );

  test(
    'messages contain real result fields without puzzle or account data',
    () {
      final results = [
        (daily, ['23 Nov 2026', '1m 42s', 'Used 2 hints']),
        (
          ShareResult.attack(score: 1800, puzzles: 18, newBest: true),
          ['1800 points', '18 puzzles', 'personal best'],
        ),
        (
          ShareResult.level(level: 500, total: 499),
          ['Level 500', '499 levels'],
        ),
        (
          ShareResult.achievement('Field Specialist', 'Earn four field marks.'),
          ['Field Specialist', 'Earn four field marks'],
        ),
        (ShareResult.research('Coin Magnet', 10), ['rank 10', 'Coin Magnet']),
        (
          ShareResult.collection(type: 'themes', owned: 20, total: 27),
          ['20 of 27 themes on Pathwise'],
        ),
      ];
      for (final (result, expected) in results) {
        for (final destination in ShareDestination.values) {
          final message = ShareContentBuilder.message(result, destination);
          for (final text in expected) {
            expect(message, contains(text));
          }
          expect(ShareLinks.playStore.allMatches(message), hasLength(1));
          expect(message, isNot(contains(RegExp('seed|coordinates|playerId'))));
        }
      }
      expect(ShareLinks.playStore, endsWith('id=com.shenmareparas.pathwise'));
      expect(SharePromptPolicy.levelMilestone(11), false);
      expect(SharePromptPolicy.levelMilestone(10500), true);
    },
  );

  test('web destinations preserve punctuation and X keeps the invitation', () {
    final result = ShareResult.achievement('Rank & file #1', 'Nice? ✓');
    final telegram = ShareContentBuilder.web(
      result,
      ShareDestination.telegram,
    )!;
    expect(telegram.host, 't.me');
    expect(telegram.queryParameters['url'], ShareLinks.playStore);
    expect(telegram.queryParameters['text'], contains('Rank & file #1'));
    expect(
      telegram.queryParameters['text'],
      isNot(contains(ShareLinks.playStore)),
    );
    final linkedIn = ShareContentBuilder.web(
      result,
      ShareDestination.linkedin,
    )!;
    expect(linkedIn.queryParameters, {'url': ShareLinks.playStore});
    final long = ShareResult.achievement('界' * 200, 'A very long award');
    final x = ShareContentBuilder.web(long, ShareDestination.x)!;
    expect(x.host, 'twitter.com');
    final text = x.queryParameters['text']!;
    final weight = text.runes.fold(
      0,
      (sum, rune) => sum + (rune <= 127 ? 1 : 2),
    );
    expect(text, contains('Think you can unlock it too?'));
    expect(
      weight + 1 + ShareContentBuilder.xShortenedLinkLength,
      lessThanOrEqualTo(280),
    );
  });

  test(
    'WhatsApp and missing web app fall back to plain-text Android chooser',
    () async {
      const service = ShareDestinationService();
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('com.shenmareparas.pathwise/share');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'chooser';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await service.open(daily, ShareDestination.whatsapp), true);
      expect(calls.map((e) => e.method), ['whatsapp', 'chooser']);
      expect(calls[1].arguments['content'], contains('23 Nov 2026'));
      expect(calls[1].arguments['content'], contains(ShareLinks.playStore));
      calls.clear();
      expect(await service.open(daily, ShareDestination.telegram), true);
      expect(calls.map((e) => e.method), ['web', 'chooser']);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await service.open(daily, ShareDestination.android), false);
    },
  );

  test(
    'LinkedIn copies the caption before opening and supports link copying',
    () async {
      final events = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('com.shenmareparas.pathwise/share');
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          events.add(call.arguments['text'] as String);
        }
        return null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        events.add(call.arguments['content'] as String);
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      const service = ShareDestinationService();
      expect(await service.open(daily, ShareDestination.linkedin), isTrue);
      expect(events.first, contains('Used 2 hints'));
      expect(events.first, contains(ShareLinks.playStore));
      expect(Uri.parse(events[1]).host, 'www.linkedin.com');
      await service.copyLink();
      expect(events.last, ShareLinks.playStore);
      await service.copyMessage(daily, ShareDestination.linkedin);
      expect(events.last, events.first);
    },
  );

  test('sharing preference persists without spending coins', () async {
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    final balance = model.coinBalance;
    model.setSharingSuggestions(false);
    await model.flush();
    expect(model.coinBalance, balance);
    final restored = AppModel(
      storage: MemoryStorage(),
      snapshot: await model.storage.load(),
    );
    expect(restored.suggestSharing, false);
    model.dispose();
    restored.dispose();
  });
}
