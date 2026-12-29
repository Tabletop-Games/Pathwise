import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/game_ui.dart';
import 'package:pathwise/views/components/tip_art.dart';
import 'package:pathwise/views/store_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

void main() {
  testWidgets('home has a pinned Store destination and no bag or Themes tile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('store-card'));
    final before = tester.getCenter(card);
    await tester.drag(find.byType(ListView).first, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getCenter(card), before);
    expect(card, findsOneWidget);
    expect(find.byTooltip('Store'), findsNothing);
    expect(find.text('Themes'), findsNothing);
    final cardWidth = tester.getSize(card).width;
    expect(cardWidth, greaterThanOrEqualTo(48));
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(StoreView), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('Coins and Premium stay visible without billing', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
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
    await tester.tap(find.text('Coins'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('free-coins')), findsOneWidget);
    expect(find.text('Purchases aren’t available right now.'), findsOneWidget);
    // The video loads inside the one Watch ad action.
    expect(find.text('Watch ad'), findsOneWidget);
    expect(find.text('Load video'), findsNothing);
    expect(
      find.text('Reward videos aren’t available right now.'),
      findsOneWidget,
    );
    // Packs show no invented price and no repeated unavailable text.
    expect(find.text('Price unavailable'), findsNothing);
    expect(find.text('500 coins'), findsOneWidget);
    expect(find.text('12 hints'), findsOneWidget);
    expect(find.text('Best value'), findsNothing);
    expect(find.textContaining('% vs'), findsNothing);
    await tester.tap(find.text('Premium'));
    await tester.pumpAndSettle();
    // One shared status line, no per-product Unavailable text.
    expect(find.text('Purchases aren’t available right now.'), findsOneWidget);
    expect(find.text('Unavailable'), findsNothing);
    expect(find.text('Complete Premium'), findsNothing);
    expect(find.text('What’s included'), findsNothing);
    final upgrades = find.byKey(const PageStorageKey('store-upgrades'));
    expect(
      find.descendant(of: upgrades, matching: find.text('Premium')),
      findsOneWidget,
    );
    for (final title in [
      'Complete Cosmetics',
      'Remove Ads',
      'Themes Forever',
      'Path Tips Forever',
    ]) {
      await tester.dragUntilVisible(
        find.text(title).first,
        upgrades,
        const Offset(0, -120),
      );
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('—'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    ads.dispose();
    billing.dispose();
  });

  testWidgets('the Store reopens on the category the player last used', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    final ads = AdService();
    final billing = BillingService(persist: (_) async => true);
    Widget store() => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: model),
        ChangeNotifierProvider.value(value: ads),
        ChangeNotifierProvider.value(value: billing),
      ],
      child: MaterialApp(
        theme: BoardPalette.palettes[PathwiseTheme.field]!.theme,
        home: const StoreView(),
      ),
    );
    await tester.pumpWidget(store());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme-card-field')), findsOneWidget);
    await tester.tap(find.text('Coins'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(store());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('free-coins')), findsOneWidget);
    for (var index = 0; index < 6; index++) {
      expect(find.text('+25 coins'), findsOneWidget);
      expect(await model.grantAdBonus('store-$index'), isTrue);
      await tester.pumpAndSettle();
    }
    expect(find.text('All claimed'), findsOneWidget);
    expect(find.text('Watch ad'), findsNothing);
    // The memory belongs to the session, so a new player starts on Themes.
    final fresh = AppModel(storage: MemoryStorage(), snapshot: {});
    expect(fresh.lastStoreCategory, 0);
    fresh.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    ads.dispose();
    billing.dispose();
  });

  test('every paid tip has a positive price and the catalogue has 19 tips', () {
    expect(PathTip.values.length, 19);
    expect(PathTip.classic.price, 0);
    for (final tip in PathTip.values.where((t) => t != PathTip.classic)) {
      expect(tip.price, isPositive, reason: tip.label);
    }
  });

  testWidgets('every tip paints upright on every theme without errors', (
    tester,
  ) async {
    for (final palette in BoardPalette.palettes.values) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(
            children: [
              for (final tip in PathTip.values)
                SizedBox.square(
                  dimension: 64,
                  child: TipArtwork(tip: tip, palette: palette),
                ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('price pills show only a coin and a number', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: PricePill(price: 100, onTap: () {})),
        ),
      ),
    );
    expect(find.text('100'), findsOneWidget);
    expect(find.byType(CoinMark), findsOneWidget);
    expect(find.textContaining('coins'), findsNothing);
  });
}
