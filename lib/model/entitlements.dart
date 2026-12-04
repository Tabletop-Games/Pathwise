import 'product_catalog.dart';

/// What a set of permanent purchases lets the player do. Every screen and
/// service asks for a capability and never inspects individual products.
enum Capability { allThemes, allPathTips, removeBannerAndExitAds }

/// The capabilities each permanent, non-consumable product grants.
const productCapabilities = <String, Set<Capability>>{
  themePassProduct: {Capability.allThemes},
  removeAdsProduct: {Capability.removeBannerAndExitAds},
  pathTipsProduct: {Capability.allPathTips},
  cosmeticsProduct: {Capability.allThemes, Capability.allPathTips},
  premiumProduct: {
    Capability.allThemes,
    Capability.allPathTips,
    Capability.removeBannerAndExitAds,
  },
};

/// Every permanent product that grants a capability.
Set<String> get entitlementProducts => productCapabilities.keys.toSet();

/// The union of capabilities granted by [owned] products. Unknown IDs and
/// consumables grant nothing.
Set<Capability> effectiveCapabilities(Iterable<String> owned) => {
  for (final product in owned) ...?productCapabilities[product],
};

/// How a permanent product reads in the Store for the current purchases.
enum ProductStatus {
  /// This product itself is owned.
  owned,

  /// A single-capability product covered by a bundle the player owns.
  included,

  /// A product whose every capability is already covered by other purchases.
  alreadyCovered,

  /// Buying adds at least one capability the player does not have yet.
  available,
}

ProductStatus productStatus(
  String product,
  Set<String> owned, {
  Set<Capability> overrides = const {},
}) {
  if (owned.contains(product)) return ProductStatus.owned;
  final needed = productCapabilities[product] ?? const <Capability>{};
  final have = {...effectiveCapabilities(owned), ...overrides};
  if (needed.isEmpty || !have.containsAll(needed)) {
    return ProductStatus.available;
  }
  return needed.length == 1
      ? ProductStatus.included
      : ProductStatus.alreadyCovered;
}

/// A short overlap note for an [available] product, or null when nothing it
/// grants is already owned. It states facts only and never a discount.
String? overlapNote(
  String product,
  Set<String> owned, {
  Set<Capability> overrides = const {},
}) {
  final needed = productCapabilities[product] ?? const <Capability>{};
  final have = {...effectiveCapabilities(owned), ...overrides};
  final overlap = needed.intersection(have);
  if (overlap.isEmpty || overlap.length == needed.length) return null;
  final names = [
    for (final capability in Capability.values)
      if (overlap.contains(capability)) _capabilityName(capability),
  ];
  return 'Includes ${names.join(' and ')}, which you already own.';
}

String _capabilityName(Capability capability) => switch (capability) {
  Capability.allThemes => 'Themes Forever',
  Capability.allPathTips => 'Path Tips Forever',
  Capability.removeBannerAndExitAds => 'Remove Ads',
};
