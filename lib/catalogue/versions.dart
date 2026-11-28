/// Version of the binary pack layout. Bumped when the header, index or record
/// layout changes in a way an older decoder would misread.
const catalogueFormatVersion = 1;

/// Version of the movement and scoring rules the catalogue boards were
/// certified under. A pack certified under other rules is never played: the
/// stored solution would no longer be the unique one.
///
/// Version 2 is Puzzle Engine 2.0: bidirectional portals, one key and gate,
/// straight-through ice.
const gameplayRulesVersion = 2;

/// Levels in the campaign that ship inside the app.
const bundledLevels = 10000;

/// Levels in every downloadable pack. Production packs always have exactly
/// this many; development fixtures may use fewer.
const productionPackSize = 10000;

/// The campaign's long-term target. Nothing in the app or the tools stops at
/// it: the manifest lists what exists, and more packs extend it.
const campaignLevels = 1000000;

/// The most levels the tools accept: 10,000 packs of [productionPackSize].
/// Level numbers are stored in 32 bits and pack numbers have six digits, so
/// the format itself reaches further.
const maxCatalogueLevels = 100000000;
