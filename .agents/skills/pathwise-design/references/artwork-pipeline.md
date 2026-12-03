# Artwork

Use the established Pathwise illustration language and the semantic asset lookups. Preserve licensing and attribution described in docs/design-system.md. Check transparency, small-size legibility, and rendering across themes.

New artwork is registered by adding its path to the matching `SemanticAsset` ID in `lib/ui/art/game_assets.dart`; screens do not change. Every semantic ID must have its own finished bundled illustration in the same change. Keep generated artwork optimized for its largest display size, and run `test/architecture/asset_validation_test.dart` to check references, transparency, and unused files.
