# Billing product handoff

This is the setup reference for the current Google Play catalogue. The app displays localized prices returned by Google Play; prices are configured in Play Console and never hard-coded.

## Current products

The permanent catalogue contains exactly five one-time, non-consumable products. The separate coin packs are consumable.

| Product ID | Play Console name | Type | Benefits |
| --- | --- | --- | --- |
| `pathwise_premium_all_access` | Premium | Non-consumable | All current and future themes, all current and future path tips, and removal of banner and exit ads |
| `pathwise_complete_cosmetics` | Complete Cosmetics | Non-consumable | All current and future themes and path tips |
| `pathwise_remove_ads` | Remove Ads | Non-consumable | Removal of banner and exit ads |
| `pathwise_themes_forever` | Themes Forever | Non-consumable | All current and future themes |
| `pathwise_path_tips_forever` | Path Tips Forever | Non-consumable | All current and future path tips |
| `pathwise_coins_500` | Starter · 500 coins | Consumable | 500 coins |
| `pathwise_coins_1250` | Bronze · 1,250 coins | Consumable | 1,250 coins |
| `pathwise_coins_3000` | Silver · 3,000 coins | Consumable | 3,000 coins |
| `pathwise_coins_7500` | Gold · 7,500 coins | Consumable | 7,500 coins |
| `pathwise_coins_18000` | Diamond · 18,000 coins | Consumable | 18,000 coins |

These five permanent products compose through capabilities in `lib/model/entitlements.dart`. Premium provides the same capabilities as owning all three individual products. Complete Cosmetics provides the same cosmetic access as owning Themes Forever and Path Tips Forever. Overlapping ownership is allowed; the Store reports whether a product is owned, included, already covered, pending, unavailable or available at its localized price. No discount or coin grant is implied.

Optional rewarded videos remain available to players who own Remove Ads or Premium.

## Retired development products

The current pre-release catalogue uses `pathwise_premium_all_access` for Premium. Leave `pathwise_premium` and `pathwise_complete_premium` out of the active Play Console lineup. The old development coin bonus is absent from the current product.

## Play Console setup

1. In Play Console, open **Monetize with Play → Products → In-app products**.
2. Create Premium under its new ID. For Complete Cosmetics, Remove Ads, Themes Forever and Path Tips Forever, retain an existing listing with matching benefits or create it if missing. Use the exact IDs and names in the table and configure each as a one-time, non-consumable product.
3. Create or retain the five coin packs as consumable products with the IDs and amounts above.
4. Set availability, countries and prices in Play Console, then activate products when the matching app version is ready. The app only shows prices returned by Google Play.
5. Add license testers and use the internal test track to verify purchases, restoration, overlaps and refunds.
6. Configure the Play Billing licensing public key as `PATHWISE_PLAY_BILLING_PUBLIC_KEY` using the secure setup in [play-console-setup.md](play-console-setup.md). Never commit the key.

A product unavailable through Play Billing appears unavailable in the Store. Prices come from Play Billing.

See also [monetization.md](monetization.md), [cloud-saves.md](cloud-saves.md#purchases-and-the-cloud) and [play-console-setup.md](play-console-setup.md#5-billing-play-console-owner-manual).
