# Billing product handoff

Everything a person needs to configure the Google Play in-app products. Prices are chosen in Play Console and are not stored in the app; the Store shows only the localized price Google Play returns.

## Products

All six permanent products are one-time, non-consumable in-app products. The five coin packs are consumable and are listed for completeness.

| Product ID | Name | Type | New | Entitlements |
| --- | --- | --- | --- | --- |
| `pathwise_remove_ads` | Remove Ads | Non-consumable | No | Remove banner and exit ads |
| `pathwise_themes_forever` | Themes Forever | Non-consumable | No | All current and future themes |
| `pathwise_premium` | Premium | Non-consumable | No | All themes, remove banner and exit ads, one-time 1,000-coin bonus |
| `pathwise_path_tips_forever` | Path Tips Forever | Non-consumable | Yes | All current and future path tips |
| `pathwise_complete_cosmetics` | Complete Cosmetics | Non-consumable | Yes | All themes and all path tips |
| `pathwise_complete_premium` | Complete Premium | Non-consumable | Yes | All themes, all path tips, remove banner and exit ads |
| `pathwise_coins_500` | Starter · 500 coins | Consumable | No | 500 coins |
| `pathwise_coins_1250` | Bronze · 1,250 coins | Consumable | No | 1,250 coins |
| `pathwise_coins_3000` | Silver · 3,000 coins | Consumable | No | 3,000 coins |
| `pathwise_coins_7500` | Gold · 7,500 coins | Consumable | No | 7,500 coins |
| `pathwise_coins_18000` | Diamond · 18,000 coins | Consumable | No | 18,000 coins |

Optional rewarded videos stay available with every ad-related entitlement.

## One-time bonus

Only `pathwise_premium` grants coins (1,000, ledger ID `premium/bonus`). The grant is idempotent, so restoring or re-verifying never grants it again. `pathwise_complete_premium` and the other products grant no coins.

## Overlaps

Purchases may overlap. Effective access is the union of everything the account owns (`lib/model/entitlements.dart`).

- Complete Cosmetics covers Themes Forever and Path Tips Forever.
- Premium covers Themes Forever and Remove Ads, not path tips.
- Complete Premium covers every other product except the coin bonus.
- Cosmetics bought with coins are never removed when a bundle is refunded.

The Store marks a product Owned, Included with your purchase (one capability covered by a bundle), Already covered (a bundle fully covered by other purchases), Pending, Unavailable or Available, and states which part of a bundle is already owned. It does not show invented discounts.

## Manual Play Console configuration

1. Create `pathwise_path_tips_forever`, `pathwise_complete_cosmetics` and `pathwise_complete_premium` under Monetize with Play, In-app products, as managed (non-consumable) products with exactly the IDs above.
2. Set names and descriptions that match the table and the Store copy, choose prices and countries, then activate them.
3. Make sure the internal test track includes the licensed testers who will buy them.
4. The new products cannot be purchased until they are created and active in Play Console. Until then the Store shows them as Unavailable and no price button. This is expected.

See also [play-console-setup.md](play-console-setup.md) and [monetization.md](monetization.md).
