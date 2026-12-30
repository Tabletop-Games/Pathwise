# Gameplay and navigation

Keep the board and current action clear. Preserve legal movement, checkpoint order, offline play, persistence and feedback described in https://tabletop-games.github.io/Pathwise/play/gameplay/. Gameplay changes require the relevant domain tests.

Home accepts Play immediately. Start Journey preparation on navigation and keep terrain decoding out of Home initialization.

Use GameNavigation on full pages outside active play, campaign results and interactive tutorials. Campaign results use the shared top-left Material back button to return to Journey. Keep the bar fixed while the destination slides in from its position in reading order. Check both directions and reduced motion. The bar owns the bottom system inset. Verify the Journey list and terrain end together at its top edge with gesture navigation enabled.

Use ResourcePill for coins, hints and streaks in headers. Keep a 48dp touch target around the visible pill.
