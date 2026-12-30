# Artwork

Achievements, Research and Boosts are the approved visual references. Preserve their artwork and layouts. Give other illustrated objects warm upper-left lighting, clear silhouettes and edges defined by the material. Achievement badges retain their outlines. Reserve vivid highlights, expressive faces and jewel-like finishes for collectible path tips, and inspect their anchors on a moving board. Journey keeps its environmental palette and isometric scenery. Use theme colours for functional controls. Preserve licensing and attribution described in https://tabletop-games.github.io/Pathwise/design/design-system/. Check transparency, small-size legibility, and rendering across themes.

New artwork is registered by adding its path to the matching `SemanticAsset` ID in `lib/ui/art/semantic_asset.dart`; screens do not change. Every semantic ID must have its own finished bundled illustration in the same change. Keep generated artwork optimized for its largest display size, and run `test/architecture/asset_validation_test.dart` to check references, transparency, and unused files.

Register board painter assets in GameAssetCache.preloadBoard, including alternate interaction states. Check that each is available on first paint. Functional controls use Material icons through PathGlyph in lib/ui/path_icon.dart.
