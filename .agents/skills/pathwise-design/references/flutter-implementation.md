# Flutter implementation

Use existing palette and GameTokens components. Keep pure rules in domain code, presentation coordination in view models, and widgets declarative. Keep pointer-only rendering inside the board pointer layer.

Reach for the shared pieces before writing a private one: `GameTokens` and `GameText` for spacing, radii and type (tabular figures through `GameText.numeric` for any number that changes), and the screen components in `lib/ui/game_components.dart` (`GamePageHeader`, `GameButton`, `GameProgressBar`, `StatTile`, `AchievementBanner`, `ResultsScaffold`, `WeeklyCalendarCell`, `CheckpointIndicator`, `GameStatePanel`, `showStandardDialog`). Ask for artwork by meaning through `SemanticAsset` and `SemanticAssetImage`; never reference an asset file from a screen. Every semantic ID must have bundled art in the same change that adds it. Provide a vector fallback for required art in case loading fails. Details are in docs/design-system.md.
