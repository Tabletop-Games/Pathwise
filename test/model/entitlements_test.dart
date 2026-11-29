import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/entitlements.dart';
import 'package:pathwise/model/product_catalog.dart';

import '../support/fixtures.dart';

void main() {
  group('capabilities', () {
    test('each product grants its own combination', () {
      expect(effectiveCapabilities([themePassProduct]), {
        Capability.allThemes,
      });
      expect(effectiveCapabilities([removeAdsProduct]), {
        Capability.removeBannerAndExitAds,
      });
      expect(effectiveCapabilities([pathTipsProduct]), {
        Capability.allPathTips,
      });
      expect(effectiveCapabilities([cosmeticsProduct]), {
        Capability.allThemes,
        Capability.allPathTips,
      });
      expect(effectiveCapabilities([premiumProduct]), {
        Capability.allThemes,
        Capability.removeBannerAndExitAds,
      });
      expect(
        effectiveCapabilities([completePremiumProduct]),
        Capability.values.toSet(),
      );
      expect(effectiveCapabilities(['pathwise_coins_500']), isEmpty);
    });

    test('store status reflects overlap without inventing discounts', () {
      expect(
        productStatus(pathTipsProduct, {cosmeticsProduct}),
        ProductStatus.included,
      );
      expect(
        productStatus(cosmeticsProduct, {themePassProduct, pathTipsProduct}),
        ProductStatus.alreadyCovered,
      );
      expect(
        productStatus(themePassProduct, {themePassProduct}),
        ProductStatus.owned,
      );
      expect(
        productStatus(completePremiumProduct, {themePassProduct}),
        ProductStatus.available,
      );
      expect(
        overlapNote(completePremiumProduct, {themePassProduct}),
        'Includes Themes Forever, which you already own.',
      );
      expect(overlapNote(themePassProduct, {}), isNull);
    });
  });

  group('model', () {
    late AppModel model;
    setUp(() {
      model = AppModel(storage: MemoryStorage(), snapshot: const {});
    });
    tearDown(() => model.dispose());

    test('Complete Premium unlocks everything and grants no coins', () async {
      expect(
        await model.applyVerifiedProduct('grant-cp', completePremiumProduct),
        isTrue,
      );
      expect(model.adFree && model.hasThemePass && model.hasPathTipPass, isTrue);
      expect(model.premium, isFalse);
      for (final tip in PathTip.values) {
        expect(model.ownsTip(tip), isTrue);
      }
      expect(
        model.transactions.where((tx) => tx.id == 'premium/bonus'),
        isEmpty,
      );
    });

    test('Path Tips Forever unlocks tips only', () async {
      await model.applyVerifiedProduct('grant-pt', pathTipsProduct);
      expect(model.hasPathTipPass, isTrue);
      expect(model.hasThemePass, isFalse);
      expect(model.adFree, isFalse);
    });

    test('revoking a bundle keeps individually bought cosmetics', () async {
      final tip = PathTip.values.firstWhere((t) => t.price > 0);
      await model.applyVerifiedProduct('grant-cc', cosmeticsProduct);
      model.reconcileOwnedProducts({});
      expect(model.hasPathTipPass, isFalse);
      expect(model.ownsTip(PathTip.classic), isTrue);
      expect(model.ownsTip(tip), isFalse);
    });

    test('an equipped tip that is no longer accessible falls back', () async {
      final tip = PathTip.values.firstWhere((t) => t.price > 0);
      await model.applyVerifiedProduct('grant-pt', pathTipsProduct);
      expect(await model.equipTip(tip), isTrue);
      expect(model.equippedTip, tip);
      model.reconcileOwnedProducts({});
      expect(model.equippedTip, PathTip.classic);
    });

    test('Premium bonus is never granted twice', () async {
      await model.applyVerifiedProduct('g1', premiumProduct);
      final after = model.coinBalance;
      await model.applyVerifiedProduct('g1', premiumProduct);
      expect(model.coinBalance, after);
    });
  });
}
