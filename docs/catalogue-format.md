# Catalogue format

The campaign is a catalogue of certified boards, produced ahead of time and read by the app. This page is the specification of the files. The code is `lib/catalogue/`; the producer is [catalogue-production.md](catalogue-production.md); the hosting is [catalogue-publishing.md](catalogue-publishing.md).

Three version numbers are kept apart:

| Version | Where | Changes when |
| --- | --- | --- |
| Format version (`catalogueFormatVersion`, now 1) | Pack header, manifest | The byte layout changes in a way an older decoder would misread. |
| Gameplay rules version (`gameplayRulesVersion`, now 2) | Pack header, manifest | The movement or scoring rules change, so a stored solution may no longer be the unique one. Version 2 is Puzzle Engine 2.0. |
| Catalogue version | Manifest, pack header (`since`) | Every publication. It only rises. |

An app reads a pack only when the format version and the rules version both equal the ones it was built for. Anything else is reported as unsupported and left alone; updating the app fixes it.

## Packs

A pack holds the levels `(n-1) × 10,000 + 1` to `n × 10,000`. Pack `000001` is levels 1–10,000, pack `000100` is levels 990,001–1,000,000. The file is `pack-NNNNNN.pwc`. Development fixtures use a smaller pack size; production packs hold exactly 10,000.

All integers are little-endian.

### Header (64 bytes)

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Magic `PWCP` |
| 4 | 2 | Format version |
| 6 | 2 | Gameplay rules version |
| 8 | 4 | Pack number |
| 12 | 4 | First level |
| 16 | 4 | Level count |
| 20 | 4 | Catalogue version in which the pack was first published |
| 24 | 2 | Flags: bit 0 = development pack |
| 26 | 2 | Records per block (64) |
| 28 | 4 | Block count |
| 32 | 4 | Index offset (64) |
| 36 | 4 | Data offset |
| 40 | 4 | Data length |
| 44 | 8 | Engine identity: a 64-bit hash of `generationVersion-sourceHash` |
| 52 | 4 | CRC-32 of bytes 0–51 |
| 56 | 8 | Reserved, zero |

The reader refuses a file whose length is not `dataOffset + dataLength`, whose block count does not match the level count, or whose header CRC fails.

### Index and blocks

After the header comes one 8-byte entry per block: the block's offset inside the data section and the CRC-32 of the stored block. Offsets start at 0 and strictly increase.

Records are grouped 64 to a block. A stored block is one method byte (0 = raw, 1 = raw deflate) followed by the payload: for each record a varint length and the record bytes. The writer deflates a block only when that makes it smaller. A block is inflated and checked against its CRC the first time a level in it is read, and the last eight blocks stay cached. Random access therefore decodes at most 64 small records to reach any level, and a damaged block costs only its 64 levels.

### Record

One record is one level: the board, its certified solution and its difficulty profile. Fields are packed least significant bit first and the record is padded to whole bytes.

| Bits | Field |
| --- | --- |
| 3 | Board size − 2 |
| 6 | Checkpoint count − 2 |
| 7 | Wall count |
| 6 | Ice tile count |
| 1 + 1 | Has a gate (key and gate), has a portal pair |
| 3 | Difficulty band |
| 4 | Archetype |
| 2 | Hardest deduction tier |
| 2 | Variant: 0 as requested, 1 other checkpoint style, 2 other archetype |
| 2 | Checkpoint style of the accepted candidate |
| 12 | Accepted candidate number |
| 10 | Difficulty × 10 |
| 10 | Deduction steps |
| 8 | Chain depth |
| 10 | Forced-move ratio × 1000 |
| 7 + 5 | Trap count, trap depth |
| 20 | Expected solve time in milliseconds (star thresholds derive from it) |
| 32 | Identity: low 32 bits of the hash of the board's canonical text |
| 7 each | Walls, as edge indices in ascending order |
| 6 each | Ice cells, ascending |
| 6 + 6 | Key cell, gate cell |
| 6 + 6 | The two portal cells |
| 6 | First cell of the route |
| 2 each | One direction for every step the rules do not force |
| 6 each | The route position of every checkpoint except the first and last |

A wall's edge index counts the horizontal edges row by row, then the vertical edges. The route is the certified solution. A step into or out of an ice tile or through a portal is not stored: the decoder replays it through `Puzzle.forcedNext`, the same function the game uses. The first and last checkpoints are the route's first and last cells.

The decoder rebuilds the board and then:

- checks every field is in range, that walls, ice and mechanic cells are valid, and that the route visits each cell once;
- replays the route through `Puzzle.rejectionFor`, so a stored solution that breaks a rule is refused;
- recomputes the board's canonical identity and compares it with the stored 32 bits.

A record that fails any check raises `CatalogueFormatException`. It never produces a different playable board. The test suite flips every bit of a record and requires each result to be refused or to decode to the same board.

The decoded profile has no technique counts and no formation list; it has the band, archetype, difficulty, tier, step, chain, forced-move, trap and expected-time values. The stars and the star multiplier come from the expected time exactly as for a generated board.

## Manifest

`manifest.json` lists every published pack. It is plain JSON with a fixed key order, so the same content always gives the same bytes. The signature covers those bytes, not their meaning.

```json
{
  "format": 1,
  "catalogueVersion": 3,
  "rulesVersion": 2,
  "channel": "production",
  "engine": "2-0123456789ab",
  "packSize": 10000,
  "totalLevels": 10000,
  "packs": [
    {
      "number": 1,
      "first": 1,
      "last": 10000,
      "bytes": 412345,
      "sha256": "…64 hex digits…",
      "since": 1,
      "package": "@tabletop-games/pathwise-pack-000001",
      "version": "1.0.0",
      "tag": "catalogue-v1"
    }
  ]
}
```

- `channel` is `production` or `development`. A store release accepts only `production`.
- Packs are listed in order with no gaps. Every pack but the last holds `packSize` levels.
- `package` and `version` name the npm package and exact version that hold the pack; `tag` names the GitHub release. Mirrors build version-pinned URLs from them, so the bytes behind a URL never change.
- `since` is the catalogue version in which the pack was first published. It is also in the pack header.

A new manifest keeps every earlier entry unchanged and appends. An app that has a pack refuses a manifest that lists it differently: packs are immutable.

## Signature

`manifest.sig` is JSON: `{"keyId": "…", "algorithm": "ed25519", "signature": "…128 hex digits…"}`. The signature is an Ed25519 signature (RFC 8032) of the exact bytes of `manifest.json`. The app carries a list of trusted public keys in `assets/catalogue/config.json`, each with an id, and verifies with the key the file names. The private key stays on the production machine and is never committed. The implementation is `lib/catalogue/ed25519.dart`, tested against the RFC's vectors.

The app also never accepts a manifest whose catalogue version is lower than the one it already uses, so a stale mirror cannot roll the catalogue back.

## Trust chain

1. The APK carries `config.json` (trusted keys and mirror templates), a signed manifest and pack 1.
2. Later packs come from a mirror. The app downloads the manifest, verifies the signature and the rules above, then downloads a pack by its pinned URL.
3. A pack is installed only if its length and SHA-256 equal the manifest's and its header and block checksums hold. The install is an atomic rename; a half-written file is never visible as a pack.
4. A pack is checked again when it is first read after a restart.

SHA-256 and the signature give authenticity. CRC-32 only catches accidental damage and tells a reader which block to distrust.

## Sizes

`validate_catalogue sizes --packs DIR` prints the encoded sizes of a real catalogue. Measured sizes, and how they were measured, are in [catalogue-production.md](catalogue-production.md#measured-sizes).
