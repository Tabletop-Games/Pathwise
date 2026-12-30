import { readFileSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";
const read = (path) => readFileSync(path, "utf8");
const game = (file) => read((process.env.GAME_DIR ?? "../game") + "/" + file);
const version = game("pubspec.yaml").match(/^version: (.+)$/m)[1];
const manifest = JSON.parse(game("assets/catalogue/manifest.json"));
const products = game("lib/model/product_catalog.dart");
const handoff = read("content/development/billing-product-handoff.mdx").split(
  "## Retired",
)[0];
const ids = [...products.matchAll(/'(pathwise_\w+)'/g)].map((m) => m[1]);
assert.deepEqual(
  ids.sort(),
  [...handoff.matchAll(/\x60(pathwise_\w+)\x60/g)].map((m) => m[1]).sort(),
  "Check the billing handoff",
);
const fields = {
  rewardedAdsPerDay: "Coin videos per day",
  starterHints: "Starting hints",
  hintPrice: "Coins per hint",
  coinAdMilestone: "Coin video milestone",
  cratesPerWindow: "Crates per window",
  freezePrice: "Coins per freeze",
  maxFreezes: "Freeze inventory limit",
};
const rules = game("lib/model/economy.dart");
const rows = Object.entries(fields).map(([key, label]) => {
  const value = rules.match(new RegExp("int get " + key + " => (\\d+);"))[1];
  return "| " + label + " | " + value + " |";
});
const prizes = JSON.parse(game("assets/data/fortune-prizes.json"));
assert.equal(
  prizes.reduce((total, item) => total + item.weight, 0),
  100,
);
const odds = prizes.map(
  ({ coins, weight }) => "| " + coins + " | " + weight + "% |",
);
const target = "content/economy/economy.mdx";
const body = read(target).split("\n## Build reference")[0].trimEnd();
const next =
  body +
  "\n\n## Build reference\n\nAndroid " +
  version +
  " · " +
  manifest.totalLevels.toLocaleString("en-US") +
  " levels in the " +
  manifest.channel +
  " manifest · " +
  manifest.packSize.toLocaleString("en-US") +
  " levels per pack.\n\n| Rule | Value |\n| --- | ---: |\n" +
  rows.join("\n") +
  "\n\n### Fortune Wheel odds\n\n| Coins | Probability |\n| ---: | ---: |\n" +
  odds.join("\n") +
  "\n";
if (process.argv.includes("--write")) writeFileSync(target, next);
else
  assert(
    next === read(target),
    "Run npm run reference and review the changed rules",
  );
assert(
  read("content/development/release.mdx").includes(version),
  "Review the release version",
);

const collection = "content/play/collection.mdx";
const tips = [
  ...rules
    .split("enum PathTip {")[1]
    .split(";")[0]
    .matchAll(/\w+\('([^']+)', (\d+)\)/g),
];
assert(tips.length > 0);
const guide =
  read(collection).split("\n## Tip prices")[0].trimEnd() +
  "\n\n## Tip prices\n\n| Tip | Coins |\n| --- | ---: |\n" +
  tips.map(([, name, cost]) => "| " + name + " | " + cost + " |").join("\n") +
  "\n";
if (process.argv.includes("--write")) writeFileSync(collection, guide);
else assert.equal(read(collection), guide, "Regenerate the tip prices");

// Play Console uses quantity names, independently of the in-game pack tiers.
for (const id of ids) {
  const pack = /^pathwise_(coins|hints)_(\d+)$/.exec(id);
  if (!pack) continue;
  const name =
    Number(pack[2]).toLocaleString("en-US") +
    " " +
    (pack[1] === "coins" ? "Coins" : "Hints");
  assert(
    handoff.includes("| " + name + " | `" + id + "` |"),
    "Check the Play Console name for " + id,
  );
}
