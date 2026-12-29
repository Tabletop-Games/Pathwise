import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/model/entitlements.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('billing outcomes are fail closed and finalize after verification and durable save', () async {
    final calls = <String>[];
    Future<BillingOutcome> process(
      PurchaseStatus status, {
      bool verified = true,
      bool saved = true,
    }) => processPurchase(
      status: status,
      verify: () async {
        calls.add('verify');
        return verified ? (id: 'grant', product: themePassProduct) : null;
      },
      persist: (_) async {
        calls.add('persist');
        return saved;
      },
      finalize: () async {
        calls.add('finalize');
      },
    );

    expect(await process(PurchaseStatus.pending), BillingOutcome.pending);
    expect(await process(PurchaseStatus.canceled), BillingOutcome.canceled);
    expect(await process(PurchaseStatus.error), BillingOutcome.rejected);
    expect(calls, isEmpty);
    expect(
      await process(PurchaseStatus.purchased, verified: false),
      BillingOutcome.rejected,
    );
    expect(calls, ['verify']);
    calls.clear();
    expect(
      await process(PurchaseStatus.purchased, saved: false),
      BillingOutcome.retry,
    );
    expect(calls, ['verify', 'persist']);
    calls.clear();
    expect(await process(PurchaseStatus.restored), BillingOutcome.complete);
    expect(calls, ['verify', 'persist', 'finalize']);
  });

  test(
    'the product catalogue has coin packs, hint packs and permanent products',
    () {
      final packs = [
        for (final entry in storeProducts.entries)
          if (entry.value.coins > 0) entry,
      ];
      expect(packs, hasLength(5));
      expect([
        for (final pack in packs) pack.value.coins,
      ], orderedEquals([500, 1250, 3000, 7500, 18000]));
      expect(storeProducts, hasLength(13));
      final hints = storeProducts.entries.where((e) => e.value.hints > 0);
      expect(hints.map((e) => e.value.hints), [12, 32, 80]);
      for (final item in hints) {
        expect(consumable(item.key), isTrue);
        expect(item.value.coins, 0);
        expect(effectiveCapabilities([item.key]), isEmpty);
      }
      expect(entitlementProducts, hasLength(5));
      expect(storeProducts.containsKey('pathwise_premium'), isFalse);
      expect(storeProducts.containsKey('pathwise_complete_premium'), isFalse);
      for (final pack in packs) {
        expect(consumable(pack.key), isTrue, reason: pack.key);
      }
      for (final id in [
        themePassProduct,
        removeAdsProduct,
        premiumProduct,
        pathTipsProduct,
        cosmeticsProduct,
      ]) {
        expect(storeProducts.containsKey(id), isTrue, reason: id);
        expect(consumable(id), isFalse, reason: id);
      }
      expect(consumable('pathwise_unknown'), isFalse);
    },
  );

  test('without build configuration billing is off and does nothing', () async {
    final service = BillingService(persist: (_) async => true);
    expect(service.enabled, isFalse);
    expect(service.buying, isFalse);
    await service.start();
    expect(service.products, isEmpty);
    service.dispose();
  });
}
