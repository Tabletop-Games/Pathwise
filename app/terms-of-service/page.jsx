import { SitePage } from '../SitePage';

export const metadata = {
  title: 'Terms of Service · Pathwise',
  description: 'Rules for playing Pathwise, using online services and buying in-game items through Google Play.',
};

const sections = [
  {
    id: 'eligibility', title: 'Who can play',
    body: <p>Pathwise is intended for players aged 16 or older, or the higher minimum age required where you live. If you cannot legally agree to these terms on your own, ask a parent or legal guardian to review and accept them with you before playing.</p>,
  },
  {
    id: 'license', title: 'Your license',
    body: <p>You may install and play Pathwise for personal use. The game, artwork and branding belong to their respective owners. Separate licenses, including the <a href="https://www.gnu.org/licenses/gpl-3.0.html">GNU General Public License</a>, govern the materials they cover. These terms do not restrict any rights those licenses or applicable law give you.</p>,
  },
  {
    id: 'fair-play', title: 'Fair play and sharing',
    body: <p>Do not submit false purchase records, exploit errors to obtain paid items, interfere with online services or use someone else’s account without permission. When you share a result, you choose the recipient and the app that sends it. Respect other people’s privacy and the rules of that app.</p>,
  },
  {
    id: 'saves', title: 'Progress and level packs',
    body: <>
      <p>You can play without creating a Pathwise account. Progress is stored on your device. Clearing app data, uninstalling the game or changing devices can erase progress that has not synced. If you use Google Play Games, check that your save has synced before switching devices.</p>
      <p>Installed puzzles work offline. Additional level packs require a connection to download. Your provider may charge for data.</p>
    </>,
  },
  {
    id: 'purchases', title: 'Purchases and refunds',
    body: <>
      <p>Purchases are optional. Google Play displays the price and processes payment. Get the payment method owner’s permission before buying anything.</p>
      <p>Coin and hint packs are consumable. Spent items do not replenish when you reinstall. Coins and hints have no cash redemption value. Permanent upgrades are tied to the purchasing Google Play account. Use that account to restore eligible purchases.</p>
      <p>For a refund, follow <a href="https://support.google.com/googleplay/answer/2479637">Google Play’s refund process</a>. A refunded or reversed purchase may lose its associated benefits. Your statutory consumer rights still apply.</p>
    </>,
  },
  {
    id: 'services', title: 'Ads and Google services',
    body: <>
      <p>Pathwise may show ads through AdMob. Rewarded videos are optional. Remove Ads and Premium disable banner and exit ads. You can still choose to watch a video for a reward.</p>
      <p>Google’s own terms apply when you use <a href="https://play.google.com/about/play-terms/">Google Play</a> and Google Play Games. Our <a href="/Pathwise/privacy-policy.html">Privacy Policy</a> explains how the game and its providers handle information and how to manage your choices.</p>
    </>,
  },
  {
    id: 'availability', title: 'Updates and access',
    body: <p>Updates may change puzzles, features or device requirements. Online features depend on third-party availability. You may stop using the game at any time. We may restrict access to services we control if necessary to prevent fraud or serious misuse, subject to applicable law.</p>,
  },
  {
    id: 'liability', title: 'Warranties and liability',
    body: <p>We cannot guarantee uninterrupted access or error-free play. To the extent permitted by law, we are not responsible for losses that were not reasonably foreseeable. Nothing here excludes liability for fraud, death or personal injury caused by negligence, or any liability or consumer guarantee that the law protects.</p>,
  },
  {
    id: 'law', title: 'Governing law and disputes',
    body: <p>The laws of the place where the provider is established govern these terms, subject to any mandatory protections where you live. You may bring a claim in any court with jurisdiction under applicable law. If a provision is unenforceable, the remaining terms continue to apply where permitted.</p>,
  },
  {
    id: 'contact', title: 'Changes and contact',
    body: <p>We will post revised terms here with an updated effective date and provide any notice required by law. For questions about these terms or to report a problem, contact Paras Shenmare at <a href="mailto:shenmareparas@gmail.com">shenmareparas@gmail.com</a>.</p>,
  },
];

export default function Terms() {
  return <SitePage title="Terms of Service"
    subtitle={<>Effective <time dateTime="2026-12-29">December 29, 2026</time></>}
    intro="These terms apply to Pathwise, the Android puzzle game provided by Paras Shenmare (Tabletop Games). By downloading or playing Pathwise, you agree to these terms."
    sections={sections}/>;
}
