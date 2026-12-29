const themePassProduct = 'pathwise_themes_forever';
const removeAdsProduct = 'pathwise_remove_ads';
const premiumProduct = 'pathwise_premium_all_access';
const pathTipsProduct = 'pathwise_path_tips_forever';
const cosmeticsProduct = 'pathwise_complete_cosmetics';

const storeProducts = {
  'pathwise_coins_500': (label: 'Starter · 500 coins', coins: 500, hints: 0),
  'pathwise_coins_1250': (label: 'Bronze · 1,250 coins', coins: 1250, hints: 0),
  'pathwise_coins_3000': (label: 'Silver · 3,000 coins', coins: 3000, hints: 0),
  'pathwise_coins_7500': (label: 'Gold · 7,500 coins', coins: 7500, hints: 0),
  'pathwise_coins_18000': (
    label: 'Diamond · 18,000 coins',
    coins: 18000,
    hints: 0,
  ),
  'pathwise_hints_12': (label: 'Starter · 12 hints', coins: 0, hints: 12),
  'pathwise_hints_32': (label: 'Bronze · 32 hints', coins: 0, hints: 32),
  'pathwise_hints_80': (label: 'Silver · 80 hints', coins: 0, hints: 80),
  themePassProduct: (label: 'All themes forever', coins: 0, hints: 0),
  removeAdsProduct: (label: 'Remove Ads', coins: 0, hints: 0),
  premiumProduct: (label: 'Premium', coins: 0, hints: 0),
  pathTipsProduct: (label: 'Path Tips Forever', coins: 0, hints: 0),
  cosmeticsProduct: (label: 'Complete Cosmetics', coins: 0, hints: 0),
};

bool consumable(String product) {
  final entry = storeProducts[product];
  return entry != null && (entry.coins > 0 || entry.hints > 0);
}
