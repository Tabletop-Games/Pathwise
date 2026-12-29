import 'package:in_app_purchase/in_app_purchase.dart';

import '../model/product_catalog.dart';

/// Coin packs in display order. Art comes from `semanticAssetForCoinPack`.
const coinPackOrder = <String>[
  'pathwise_coins_500',
  'pathwise_coins_1250',
  'pathwise_coins_3000',
  'pathwise_coins_7500',
  'pathwise_coins_18000',
];

final hintPackOrder = List<String>.unmodifiable([
  for (final entry in storeProducts.entries)
    if (entry.value.hints > 0) entry.key,
]);

/// Compare Play's current prices within one resource and currency.
/// Suppress the badge if an offer is missing or the best rate is tied.
String? bestValuePack(List<String> ids, List<ProductDetails> products) {
  String? currency, winner;
  var best = double.infinity;
  for (final id in ids) {
    final offers = products.where((p) => p.id == id);
    if (offers.length != 1) return null;
    final offer = offers.single;
    currency ??= offer.currencyCode;
    if (offer.currencyCode != currency ||
        !offer.rawPrice.isFinite ||
        offer.rawPrice <= 0)
      return null;
    final item = storeProducts[id]!;
    final cost = offer.rawPrice / (item.coins + item.hints);
    if ((cost - best).abs() < 1e-9) {
      winner = null;
    } else if (cost < best) {
      best = cost;
      winner = id;
    }
  }
  return winner;
}

String? recommendedCoinPack(int shortfall) {
  if (shortfall <= 0) return null;
  final packs =
      storeProducts.entries
          .where((entry) => entry.value.coins >= shortfall)
          .toList()
        ..sort((a, b) => a.value.coins.compareTo(b.value.coins));
  return packs.isEmpty ? null : packs.first.key;
}
