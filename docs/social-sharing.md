# Social sharing

Pathwise prepares text using the result shown in the game. The game opens Android’s share sheet, where players choose the destination and decide whether to send or publish the result. Every destination includes the same [Pathwise listing](https://play.google.com/store/apps/details?id=com.shenmareparas.pathwise). The URL may be inaccessible to the public before launch. The game and clipboard work independently of the listing.

| Where | Shareable information |
| --- | --- |
| Daily completion | The finished board’s challenge date, elapsed time, number of hints, and a personal-best flag when earned |
| Time Attack results | Score, puzzles solved, and a personal-best flag. Ranked positions are unavailable |
| Completed levels and Statistics | Levels 10, 25, 50, 100, 250, 500, 1,000, and every 500 thereafter |
| Statistics and Google Play Achievements | Earned Pathwise achievements and locally earned or Google-confirmed achievements |
| Research and Themes | Maximum Research ranks and individually earned prestige themes |

## Sharing and privacy

The game hands plain text to the Android share sheet. Android manages available apps and clipboard actions. Pathwise sends no images, route coordinates, seeds, contacts or Google account details. Opening the share sheet has no effect on rewards.

Turn off **Suggest sharing achievements** in Settings to remove the share suggestion from completion banners. The banners still open Achievements, and claimed achievements still have a share action.

## Verification

Flutter tests exercise the typed templates, X length budget, URL encoding, clipboard order, missing-app fallback and the sharing preference. For live Android checks see [publisher setup](../docs/play-console-setup.md#3-play-games-services-project-play-console-owner).
