# Play Games

The Android bridge uses Play Games Services v2 for sign-in, native achievement and leaderboard views, and Saved Games for cloud progress (see [cloud saves](cloud-saves.md)). Sign-in is optional. Achievement eligibility is recorded on the device and synchronized when Play Games is available; gameplay does not need it. Players can open configured leaderboards and submit their score after a finished, unassisted Time Attack with a positive score. Configure one numeric, highest-score-first board per duration using the keys `Time Attack · 1 min`, `Time Attack · 3 min` and `Time Attack · 5 min` in `PATHWISE_GAMES_LEADERBOARDS`. Scores are calculated on the device.

See [Google Play achievements](google-play-achievements.md) for the achievement catalogue, synchronization rules and Console setup, and [play-console-setup.md](play-console-setup.md#3-play-games-services-project-play-console-owner) for the publisher checklist.
