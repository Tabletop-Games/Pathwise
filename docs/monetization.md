# Monetization

Live ads and billing are off by default. Enable them only after the checklist in [play-console-setup.md](play-console-setup.md) is complete, using the Play internal track and AdMob test units first. Build flags are in [development.md](development.md#configuration). Reward values and limits are in [economy.md](economy.md#ads).

## Advertising

| Format | Placement |
| --- | --- |
| Adaptive banner | Standard puzzle screen, hidden for Remove Ads and Premium |
| Interstitial | After a completed campaign or Daily exit, spaced by the ad-frequency rules, never during play |
| Rewarded | Hint shop, Store coins, Boosts, falling crate, Fortune Wheel, campaign completion multiplier, mystery reward |

Gameplay never waits for an ad. Optional rewarded videos remain available to ad-free players. Rewards come only from the SDK's earned callback: dismissal, load failure or show failure pays nothing, and each reward instance pays once. Android debug and profile builds use Google's sample ad units. The release build can run consent (UMP) with production metadata while blocking ad requests.

The Fortune Wheel loads an optional video when requested and offers a retry if no reward was received.

Rewards are verified on the device, which is weaker than server-side verification; see [security.md](security.md).

## Purchases

The Store sells coin and hint packs (consumable) and five permanent, non-consumable products through Google Play Billing:

| Product | Effect |
| --- | --- |
| Coin packs | Coins, five sizes, localized Play prices |
| Hint packs | 12, 32 or 80 hints at localized Play prices |
| Remove Ads | Removes banner and exit ads; optional rewarded videos remain |
| Themes Forever | Unlocks every current and future theme |
| Path Tips Forever | Unlocks every current and future path tip |
| Complete Cosmetics | Every current and future theme and path tip |
| Premium | Every current and future theme and path tip, and removes banner and exit ads |

Entitlements are resolved in one place, `lib/model/entitlements.dart`. Each product maps to capabilities (all themes, all path tips, remove banner and exit ads), and the effective capabilities are the union over everything the account owns. `AppModel` exposes `hasThemePass`, `hasPathTipPass` and `adFree` from that union, so no screen inspects individual products. Overlap is allowed: the Store shows Owned, Included with your purchase, Already covered, Pending, Unavailable or Available, and states which part of a bundle the player already owns. It never invents a discount.

Cosmetics bought with coins are never removed when a bundle is refunded. An equipped theme or path tip that is no longer accessible falls back to the default. Premium has no coin bonus; it grants the same three capabilities as owning all three individual products. Complete Cosmetics grants the same cosmetic access as owning Themes Forever and Path Tips Forever.

The five permanent product IDs are `pathwise_premium_all_access`, `pathwise_complete_cosmetics`, `pathwise_remove_ads`, `pathwise_themes_forever` and `pathwise_path_tips_forever`. The app and Play Console must use these exact IDs. The old `pathwise_premium` product had materially different benefits and is retired from the current catalogue; see [billing-product-handoff.md](billing-product-handoff.md) for setup.

The app verifies the Play-signed purchase on the device against the configured licensing public key, checks package, product and token, saves the grant (keyed by a hash of the purchase token) and only then consumes or acknowledges it. Pending and cancelled purchases never grant. On start the app asks Google Play which permanent products the account owns and sets entitlements to match, so refunds and reinstalls are reconciled. Consumed coin and hint packs cannot be rebuilt from Billing after save loss. If billing is unavailable the Coins and Premium tabs show one shared message and no price button, never an invented price.

Product IDs are in `lib/model/product_catalog.dart`.

### Proposed launch prices

Independent US and India launch targets. Play Console controls live prices. Keep the client on the localized billing response.

| Product | USD | INR |
| --- | ---: | ---: |
| 500 coins | 0.99 | 29 |
| 1,250 coins | 1.99 | 59 |
| 3,000 coins | 3.99 | 119 |
| 7,500 coins | 8.99 | 269 |
| 18,000 coins | 17.99 | 549 |
| Remove Ads | 2.99 | 99 |
| Path Tips Forever | 3.99 | 129 |
| Themes Forever | 5.99 | 199 |
| Complete Cosmetics | 7.99 | 259 |
| Premium | 9.99 | 329 |
