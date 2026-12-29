import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/game_ui.dart';
import 'package:pathwise/viewmodels/store_viewmodel.dart';
import 'package:pathwise/views/components/puzzle_board.dart';
import 'package:pathwise/views/components/tip_art.dart';
import 'package:pathwise/views/store_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

ProductDetails _price(String id, double price, [String currency = 'AED']) =>
    ProductDetails(
      id: id,
      title: id,
      description: id,
      price: '$currency $price',
      rawPrice: price,
      currencyCode: currency,
    );

class _Billing extends BillingService {
  _Billing() : super(persist: (_) async => true);
  @override
  bool get enabled => true;
  String? requested;
  @override
  Future<void> buy(ProductDetails product) async {
    requested = product.id;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hint packs beat coin conversion and compare actual local prices', () {
    for (final (i, id) in hintPackOrder.indexed) {
      expect(
        storeProducts[id]!.hints,
        greaterThan(
          storeProducts[coinPackOrder[i]]!.coins ~/ economy.hintPrice,
        ),
      );
    }
    final ids = hintPackOrder;
    final offers = [
      _price(ids[0], 3.79),
      _price(ids[1], 7.69),
      _price(ids[2], 14.99),
    ];
    expect(bestValuePack(ids, offers), ids[2]);
    expect(bestValuePack(ids, offers.take(2).toList()), isNull);
    offers[2] = _price(ids[2], 24);
    expect(bestValuePack(ids, offers), ids[1]);
    offers[1] = _price(ids[1], 9.6);
    expect(bestValuePack(ids, offers), isNull);
    offers[1] = _price(ids[1], 1, 'USD');
    expect(bestValuePack(ids, offers), isNull);
  });

  testWidgets(
    'coins and hints appear side by side and only the tapped pack is purchased',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(storage: MemoryStorage(), snapshot: {});
      final ads = AdService();
      final billing = _Billing();
      addTearDown(model.dispose);
      addTearDown(ads.dispose);
      addTearDown(billing.dispose);
      billing.products.addAll([
        for (final (i, id) in coinPackOrder.indexed)
          _price(id, [3.79, 7.69, 14.99, 30.99, 57.99][i]),
        for (final (i, id) in hintPackOrder.indexed)
          _price(id, [3.79, 7.69, 14.99][i]),
      ]);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: model),
            ChangeNotifierProvider.value(value: ads),
            ChangeNotifierProvider<BillingService>.value(value: billing),
          ],
          child: const MaterialApp(
            home: StoreView(section: StoreSection.coins),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final coin = find.byKey(const ValueKey('pack-pathwise_coins_500'));
      final hint = find.byKey(const ValueKey('pack-pathwise_hints_12'));
      expect(tester.getTopLeft(coin).dy, tester.getTopLeft(hint).dy);
      expect(tester.getTopLeft(coin).dx, lessThan(tester.getTopLeft(hint).dx));
      expect(find.text('Best value'), findsNothing);
      final winners = find.byWidgetPredicate(
        (w) =>
            w.key == const ValueKey('award-pathwise_coins_18000') ||
            w.key == const ValueKey('award-pathwise_hints_80'),
      );
      expect(winners, findsNWidgets(2));
      expect(
        tester.getTopLeft(winners.first).dy,
        tester.getTopLeft(winners.last).dy,
      );
      expect(
        tester.getTopLeft(winners.last).dy,
        lessThan(tester.getTopLeft(coin).dy),
      );
      final offer = find.descendant(
        of: find.byKey(const ValueKey('pack-pathwise_hints_32')),
        matching: find.text('AED 7.69'),
      );
      await tester.ensureVisible(offer);
      await tester.pumpAndSettle();
      expect(offer, findsOneWidget);
      expect(find.text('Bronze'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining('Buys '), findsNothing);
      await tester.tap(offer);
      expect(billing.requested, 'pathwise_hints_32');

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('store exposes the approved five paid products and five coin packs', () {
    expect(coinPackOrder, [
      'pathwise_coins_500',
      'pathwise_coins_1250',
      'pathwise_coins_3000',
      'pathwise_coins_7500',
      'pathwise_coins_18000',
    ]);
    expect(
      {
        premiumProduct,
        cosmeticsProduct,
        removeAdsProduct,
        themePassProduct,
        pathTipsProduct,
      }.length,
      5,
    );
    expect(storeProducts.containsKey('pathwise_complete_premium'), isFalse);
  });

  test('catalogue identifiers and independent initial prices are stable', () {
    expect(PathTip.values.length, 19);
    expect(PathTip.values.map((e) => e.name).toSet().length, 19);
    expect(PathTip.classic.price, 0);
    expect(
      PathTip.byPrice.map((t) => t.price),
      orderedEquals([
        0,
        125,
        200,
        300,
        350,
        450,
        600,
        750,
        900,
        1100,
        1250,
        1500,
        1800,
        2400,
        2700,
        3200,
        4000,
        6500,
        8000,
      ]),
    );
    expect(PathTip.fromId('invalid'), isNull);
    expect(PathTip.fromId('arrow'), isNull);
  });

  test('invalid saved identifiers default safely to classic', () {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'ownedTips': ['unknown', 'crystal'],
        'equippedTip': 'unknown',
      },
    );
    expect(model.ownsTip(PathTip.classic), isTrue);
    expect(model.ownsTip(PathTip.crystal), isTrue);
    expect(model.equippedTip, PathTip.classic);
    model.dispose();
  });

  testWidgets('saved ad reward counts up and floats the credited amount', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              BalanceChip(
                coins: 20,
                rewardAnimationFrom: 5,
                rewardAmount: 15,
                rewardAnimationId: 1,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('5'), findsOneWidget);
    expect(find.text('+15'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 450));
    final balanceText = find.descendant(
      of: find.byType(BalanceChip),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Text && RegExp(r'^\d+$').hasMatch(widget.data ?? ''),
      ),
    );
    final visibleBalance = int.parse(tester.widget<Text>(balanceText).data!);
    expect(visibleBalance, greaterThan(5));
    expect(visibleBalance, lessThan(20));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('20'), findsOneWidget);
    expect(find.text('+15'), findsOneWidget);
  });

  testWidgets('theme and tip directories share collection progress in footer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    final ads = AdService();
    final billing = BillingService(persist: (_) async => true);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: model),
          ChangeNotifierProvider.value(value: ads),
          ChangeNotifierProvider.value(value: billing),
        ],
        child: const MaterialApp(home: StoreView()),
      ),
    );
    await tester.pumpAndSettle();

    final themesScroll = find.byKey(const PageStorageKey('store-themes'));
    await tester.scrollUntilVisible(
      find.text('Themes on Pathwise'),
      240,
      scrollable: find.descendant(
        of: themesScroll,
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('4 / 27'), findsOneWidget);
    expect(find.text('Share collection'), findsOneWidget);

    await tester.tap(find.text('Path tips'));
    await tester.pumpAndSettle();
    final tipsScroll = find.byKey(const PageStorageKey('store-tips'));
    await tester.scrollUntilVisible(
      find.text('Path tips on Pathwise'),
      240,
      scrollable: find.descendant(
        of: tipsScroll,
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('1 / 19'), findsOneWidget);
    expect(find.text('Share collection'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    ads.dispose();
    billing.dispose();
  });

  test('tip purchase atomically debits and equips', () async {
    final storage = MemoryStorage();
    final model = AppModel(
      storage: storage,
      snapshot: {
        'ledger': [
          {
            'id': 'starter',
            'label': 'Welcome',
            'amount': 320,
            'at': '2026-01-01T00:00:00Z',
          },
        ],
      },
    );
    final results = await Future.wait([
      model.buyTip(PathTip.crystal),
      model.buyTip(PathTip.crystal),
    ]);
    expect(results.where((x) => x).length, 1);
    expect(model.coinBalance, 120);
    expect(model.ownsTip(PathTip.crystal), isTrue);
    expect(model.equippedTip, PathTip.crystal);
    final saved = await storage.load();
    final restored = AppModel(storage: storage, snapshot: saved);
    expect(restored.coinBalance, 120);
    expect(restored.ownsTip(PathTip.crystal), isTrue);
    expect(restored.equippedTip, PathTip.crystal);
    model.dispose();
    restored.dispose();
  });

  test(
    'insufficient balance and failed persistence do not issue duplicate debits',
    () async {
      final store = MemoryStorage();
      final model = AppModel(storage: store, snapshot: {});
      expect(await model.buyTip(PathTip.crystal), isFalse);
      expect(model.coinBalance, 50);
      expect(model.ownsTip(PathTip.crystal), isFalse);
      model.dispose();
      final rich = AppModel(
        storage: store,
        snapshot: {
          'ledger': [
            {
              'id': 'starter',
              'label': 'Welcome',
              'amount': 270,
              'at': '2026-01-01T00:00:00Z',
            },
          ],
        },
      );
      store.fail = true;
      expect(await rich.buyTip(PathTip.crystal), isFalse);
      expect(rich.storageError, isTrue);
      expect(await rich.buyTip(PathTip.crystal), isFalse);
      expect(rich.coinBalance, 270);
      expect(rich.ownsTip(PathTip.crystal), isFalse);
      expect(rich.equippedTip, PathTip.classic);
      store.fail = false;
      expect(await rich.flush(), isTrue);
      final restored = AppModel(storage: store, snapshot: await store.load());
      expect(restored.ownsTip(PathTip.crystal), isFalse);
      expect(restored.coinBalance, 270);
      rich.dispose();
      restored.dispose();
    },
  );

  for (final theme in [
    PathwiseTheme.field,
    PathwiseTheme.blackwater,
    PathwiseTheme.amoledCarbon,
    PathwiseTheme.signal,
  ]) {
    testWidgets('tip illustrations paint with ${theme.label} palette', (
      tester,
    ) async {
      final palette = BoardPalette.palettes[theme]!;
      await tester.pumpWidget(
        MaterialApp(
          theme: palette.theme,
          home: Scaffold(
            body: GridView.count(
              crossAxisCount: 4,
              children: [
                for (final tip in PathTip.values)
                  TipArtwork(tip: tip, palette: palette),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(GridView), const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Rocket path tip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(320, 700),
    const Size(390, 850),
    const Size(700, 900),
  ]) {
    testWidgets('store categories and original artwork fit $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(storage: MemoryStorage(), snapshot: {});
      final ads = AdService();
      final billing = BillingService(persist: (_) async => true);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: model),
            ChangeNotifierProvider.value(value: ads),
            ChangeNotifierProvider.value(value: billing),
          ],
          child: MaterialApp(
            theme: BoardPalette.palettes[PathwiseTheme.field]!.theme,
            home: const StoreView(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Store'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('theme-card-field')), findsOneWidget);
      final ownedCard = find.byKey(const ValueKey('theme-card-blackwater'));
      final equip = find.descendant(
        of: ownedCard,
        matching: find.text('Equip'),
      );
      final upgrade = find.descendant(
        of: ownedCard,
        matching: find.text('Upgrade'),
      );
      expect(
        tester.getCenter(equip).dy,
        closeTo(tester.getCenter(upgrade).dy, 1),
      );
      expect(
        tester.getCenter(equip).dx,
        lessThan(tester.getCenter(upgrade).dx),
      );
      expect(find.textContaining('Theme mastery'), findsNothing);
      final grid = tester.widget<SliverGrid>(
        find.descendant(
          of: find.byKey(const PageStorageKey('store-themes')),
          matching: find.byType(SliverGrid),
        ),
      );
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        size.width >= 450 ? 3 : 2,
      );
      await tester.tap(find.text('Path tips'));
      await tester.pumpAndSettle();
      final tips = tester.widget<SliverGrid>(
        find.descendant(
          of: find.byKey(const PageStorageKey('store-tips')),
          matching: find.byType(SliverGrid),
        ),
      );
      expect(
        (tips.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        size.width >= 450 ? 3 : 2,
      );
      expect(find.byType(TipArtwork), findsWidgets);
      final card = find.byKey(const ValueKey('tip-card-crystal'));
      await tester.tap(
        find.descendant(of: card, matching: find.byType(TipArtwork)),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Up'), findsNothing);
      expect(find.byTooltip('Right'), findsNothing);
      expect(find.byTooltip('Down'), findsNothing);
      expect(find.byTooltip('Left'), findsNothing);
      expect(model.equippedTip, PathTip.classic);
      final preview = tester.widget<LevelOneBoardPreview>(
        find.descendant(
          of: find.byType(GameDialog),
          matching: find.byType(LevelOneBoardPreview),
        ),
      );
      expect(preview.tip, PathTip.crystal);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
      ads.dispose();
      billing.dispose();
    });
  }

  testWidgets(
    'TipArtwork in Store omits circular contrast ring on signal/amoled',
    (tester) async {
      for (final theme in [PathwiseTheme.signal, PathwiseTheme.amoledCarbon]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TipArtwork(
                tip: PathTip.crystal,
                palette: BoardPalette.palettes[theme]!,
              ),
            ),
          ),
        );
        expect(find.byType(DecoratedBox), findsNothing);
      }
    },
  );
}
