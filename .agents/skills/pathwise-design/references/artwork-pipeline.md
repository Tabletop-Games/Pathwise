# Artwork

Use existing artwork and asset lookups. Preserve licensing and attribution described in docs/design-system.md. Check asset transparency and rendering across themes.

New artwork is registered by replacing the path of its `SemanticAsset` ID in `lib/ui/art/game_assets.dart`; screens do not change. `SemanticAsset.isPlaceholder` lists the IDs still waiting for art. Keep the single shared placeholder `assets/placeholders/transparent.png` and do not add more.
