/// Campaign levels whose first board repeated an earlier or later level's, as
/// found by `tool/validate_catalogue.dart`, mapped to the salt that gives them a
/// different board. Everything else is generated with no salt.
///
/// This table is data, not a rule: regenerate it with
/// `validate_catalogue emit-salts` whenever `generationVersion` or the engine
/// changes, and check the whole catalogue again. Levels beyond the validated
/// range never need an entry; they are generated directly from their number.
const levelSalts = <int, int>{};
