# Puzzle engine

How Pathwise builds, certifies and rates its boards. Rules a player sees are in [gameplay.md](gameplay.md); this file is for people changing the generator.

The engine is pure Dart under `lib/logic`. It has no Flutter imports, no clock and no network. The same spec gives the same board on every device.

It runs in two places. The **catalogue tool** (`tool/validate_catalogue.dart`) uses it ahead of time to produce the campaign: every campaign level is a certified board stored in a signed pack ([catalogue-production.md](catalogue-production.md)), and the app reads it instead of generating it. The **app** uses it at run time for Daily Challenge and Time Attack, and for the campaign in debug builds that bundle no catalogue.

## Principle

A board is good when the player has to understand its structure to solve it, not when it contains many mechanics, many walls or few checkpoints. Solvability is a minimum. Every accepted board:

1. has exactly one solution, proved by the exact solver;
2. can be solved by sound logic alone, with no guessing;
3. keeps only walls, ice, gates and portals that change how it is solved;
4. lands in the difficulty band it was asked for;
5. is built from its spec alone, deterministically.

Do not raise difficulty by adding walls, mechanics or cells, or by deleting checkpoints. Difficulty comes from deductions that the player has to find.

## Rules in one place

`lib/logic/puzzle.dart` is the only definition of movement. The gesture controller, the solver, the deduction engine, the generator, restore and hints all call `Puzzle.rejectionFor` and `Puzzle.forcedNext`.

| Mechanic | Rule |
| --- | --- |
| Checkpoints | Visited in order. The highest one is the last cell. |
| Walls | Block the edge between two neighbouring cells. |
| Ice | The route passes straight through the cell. |
| Key and gate | The gate cell may be entered only after the key cell. One pair per board. |
| Portal | One pair. Entering either cell comes out of the other, so the route always uses the link, in either direction. Which direction is part of the puzzle. |

One key and gate pair is supported. More pairs were considered and left out: they would need pairing marks that do not rely on colour, new tutorials and a larger solver state, and a single pair already carries real dependencies (a key reached from one region before a gate in another).

Mechanic cells are disjoint. Ice, key, gate and portal cells are never checkpoints.

## Files

| File | Responsibility |
| --- | --- |
| `puzzle.dart`, `game_controller.dart` | Rules and route editing |
| `puzzle_solver.dart` | Exact search: `solve`, `findRoute` |
| `engine/deduction.dart` | Human-style logic solver and technique catalogue |
| `test/support/hint_explainer.dart` | Names the deduction behind the next move |
| `engine/structure.dart` | Wall formation shapes and archetype skeletons |
| `engine/construct.dart` | One generation attempt and all acceptance gates |
| `engine/difficulty.dart` | Difficulty score, bands, walk analysis, solve-time estimate |
| `engine/fingerprint.dart` | Symmetry-canonical board identity and similarity |
| `engine/schedule.dart` | Campaign, Daily and Time Attack specs |
| `engine/spec.dart` | `PuzzleSpec`, `generationVersion` |
| `puzzle_generator.dart` | `generatePuzzle`: attempts, selection, relaxation (run time) |
| `tool/catalogue/production/` | The catalogue tool: candidates, the accepted-level log, the duplicate index, export, signing, verification ([catalogue-production.md](catalogue-production.md)) |
| `lib/catalogue/` | The catalogue format, packs, manifest, signatures, repository and downloader ([catalogue-format.md](catalogue-format.md)) |
| `puzzle_service.dart` | Isolate builds, cache, merging, prefetch, cancellation |
| `puzzle_profile.dart` | Bands, archetypes, `PuzzleProfile` |

## Generation

`generatePuzzle(spec)` runs up to 36 independent attempts (14 for Time Attack) and keeps the better of the first two that pass every gate. Each attempt gets its own seed from `spec.key` and its index, so earlier attempts never change later ones.

One attempt:

1. **Skeleton.** The archetype draws wall formations: staggered bars (corridors), rooms with one doorway (chambers), a dividing line with one or two gaps (bottleneck), several interacting shapes (interlock), or for portal boards often a gap-free wall that only the portal crosses. Shapes are polylines on the lattice of grid corners (bar, L, U, zigzag, tee, hook), so they are composed, not looked up. Wall totals are capped by board size and the cells must stay connected.
2. **Endpoints.** Cells with one open side must be the start or finish, so they are chosen first. Colour parity decides which pairs can work.
3. **Route.** A randomised search with the solver's pruning finds one full route through the walled board.
4. **Uniqueness by removing alternatives.** With two checkpoints the board has many solutions. While it does, the solver returns another solution and the generator adds the constraint that removes it: a checkpoint where the two routes disagree most, a wall formation that blocks the other route and spares this one, an ice cell where this route is straight and the other turns, or a key and gate in an order only this route respects. Every mechanic exists because it kills a specific wrong route.
5. **Logic.** Checkpoints are added until sound logic solves the board.
6. **Frontier.** Checkpoints are removed one at a time while the exact solver still says unique and logic still solves it. This is the hardest version of the structure.
7. **Relevance.** Each wall formation, ice cell and gate is removed in turn. See below.
8. **Difficulty.** Checkpoints are given back until the board is no harder than its style allows (`guided`, `standard` and `sparse` aim at 15 %, 55 % and 90 % of the band). The test is the whole difficulty, the deductions plus the walk's bonus; judging the deductions alone left finished boards above their band by that bonus. A cell that holds an ice tile, a key, a gate or a portal end is never given back as a checkpoint, and a clue that would idle a mechanic is skipped in favour of the next one.
9. **Final gates.** Exact certification with a large budget, full logic solve, walk analysis, band check, triviality check.

If a spec cannot be met, `generatePuzzle` relaxes it in a fixed order (one band down with guided checkpoints, two bands down, an easy open board) and records the level in `PuzzleProfile.fallback`. It never returns an uncertified board. As a last resort it numbers every cell, which is certified by construction. The tests assert that scheduled specs never reach that point.

All budgets are counts of attempts, nodes or propagations. Nothing depends on elapsed time, so a slow device produces the same board.

## Exact certification

`solve` is a depth-first search over routes using `Puzzle.rejectionFor`. It reports `none`, `unique`, `multiple` or `inconclusive`. A search that runs out of nodes is `inconclusive` and never certifies anything.

Pruning is sound, because it only discards states that cannot be completed:

- every unvisited cell keeps enough unvisited neighbours (two, one for the finish, two opposite ones for ice);
- every unvisited cell stays connected to the tip;
- the remaining steps cover the shortest distances between the remaining checkpoints;
- on boards without a portal the colours of the remaining cells alternate as a route does.

Distances and connectivity ignore gates, ice and checkpoint order, so they are relaxations. Parity is skipped when a portal can join two cells of one colour. Dead states are memoised on the unvisited set, the tip and, where the rules need it, the previous cell.

`test/support/reference.dart` is an independent reading of the rules that shares no code with the engine. `solver_test.dart` checks the solver against it on every small 3×3 board and on random boards with every mechanic.

## Logic engine

`deduce` works on the edges of the route (in, out or undecided) and uses only rules a player can apply from the board. It never receives the solution.

| Technique | Tier | Meaning |
| --- | --- | --- |
| `portal_link` | 1 | The portal link is always used. |
| `forced_degree` | 1 | A cell with exactly as many open sides as it needs uses them all. |
| `saturated_cell` | 1 | A cell that already has its edges uses no others. |
| `ice_straight` | 1 | An ice cell is crossed in a straight line. |
| `no_loop` | 1 | Joining two ends of one piece of route would close a loop. |
| `order_merge` | 1 | Joining two pieces would put checkpoints out of order. |
| `probe_dead_end` | 2 | Assuming an edge forces a chain that strands a cell. |
| `probe_order` | 2 | Assuming an edge breaks checkpoint order or the key before the gate. |
| `probe_isolation` | 2 | Assuming an edge splits the board into parts one route cannot visit (cut cells, pockets, regions). |
| `probe_budget` | 3 | Assuming an edge leaves too few cells to reach the checkpoints. |
| `probe_deep` | 3 | An assumption inside an assumption. |

Tier 1 runs in layers: each pass reads a frozen board and applies its decisions together, so the number of passes is the length of the longest chain of dependent deductions (`depth`). Tiers 2 and 3 are bounded lookahead, labelled by the kind of contradiction found, not a free search. A board is solved when logic decides every edge and the resulting route is valid. Anything that needs a guess is reported as `unknownEdges`.

Every step carries a technique id, the edge, the cell that caused it, a tier, a depth and a plain-language explanation (`techniqueText`).

## Difficulty

`logicDifficulty` is the sum of three parts, each capped so none hides a weakness in another:

- propagation, at most 40: weighted tier-1 steps and the chain depth;
- lookahead, at most 30: the number of tier-2 deductions;
- deep reasoning, at most 30: the number of tier-3 deductions.

`analyzeWalk` plays the certified route and, at every move, runs the exact solver on each wrong legal alternative. It reports the share of forced moves, how many wrong options exist and how deep the worst one can be followed. These add up to 8 points.

| Band | Difficulty | Highest tier |
| --- | --- | --- |
| beginner | below 10 | 1 |
| easy | 10–20 | 1 |
| intermediate | 20–32 | 2 |
| advanced | 32–44 | 3 |
| expert | 44–54 | 3 |
| master | 54 and up | 3 |

Bands are internal. The UI shows none of them.

The score is an estimate. It has been checked against the logic engine and the exact solver, not against players. `expectedSolveMs` models a competent player from the decisions and deductions on the board and drives the star thresholds (`star_rating.dart`: expected time ÷ 16 s, rounded to a quarter, clamped to 1×–4×). Calibrate both with real solve times when they exist.

Board size still raises difficulty, because a larger board holds longer chains. `sizesFor` in `schedule.dart` lists the sizes at which each archetype reliably reaches each band, measured with the grid mode of `tool/puzzle_lab.dart`.

## Relevance

For every wall formation, ice cell and the gate, the generator removes it and re-solves:

- **essential**: the board gains a second solution or the search becomes inconclusive;
- **supporting**: still unique, but logic needs more (a higher tier, a worse score, or it no longer finishes);
- **redundant**: nothing changes.

Redundant parts are deleted, and a board that keeps one is rejected. Walls are judged as whole formations, because a barrier can matter only as a whole. Archetypes that promise structure (corridors, chambers, bottleneck, interlock) must keep a formation of at least `max(4, size − 1)` edges or one of the named shapes. A portal is essential by construction, because the route uses it. Its cells are chosen far apart, or on opposite sides of a gap-free wall.

## Campaign, Daily and Time Attack

`campaignSpec(level)` is a pure function of the level, with no cap. It says what a level asks for: its band, size, mechanics and archetype. The board a player sees is the one the catalogue holds for that level, produced to that spec.

- Levels 1–20 are open boards (checkpoint order and parity). Walls arrive at level 21, ice at 61, gates at 101 and portals at 141. Each introduction is a small, guided board with that mechanic alone, and the next nine levels practise it alone.
- From level 181 boards may combine mechanics. From 261 combinations are more common and boards with three mechanics appear.
- Difficulty follows `baseDifficulty(level)`, which rises from zero and levels off, plus a wave inside each block of ten: a breather, a hard board at the end. Late levels move between intermediate, advanced and expert, with an occasional master board.
- Walls alone reach advanced. Harder boards add a second mechanic. Gate boards start at intermediate because a gate shows only in lookahead. Walls, ice and portals start at easy: the easiest board that still depends on one of them is not a beginner board, so a breather level keeps its mechanic and asks for an easy board instead.
- Tutorials are content-triggered by the board, not by level.

`dailySpec(day, checkpoint)`: two warm-ups (4×4 open, then 5×5 open or walls) and a 6×6 daily board whose theme cycles through every mechanic with the day number.

`attackSpec(key, index)`: boards grow from 4×4 to 7×7 with open boards and simple walls only, short logic, and guided, standard or sparse checkpoints. `PuzzleService` builds the next board while the current one is played.

## Determinism and failure handling

- Seeds come from `puzzleSeed('pathwise-engine-$generationVersion/${spec.id}')`; the catalogue tool's candidate *c* of a level appends `#c` to the id (`PuzzleSpec.candidate`). Bump `generationVersion` whenever a change would alter generated boards.
- `PuzzleRandom` is a fixed 32-bit generator. Never use `dart:math` `Random`, `DateTime` or set iteration order for decisions.
- A save stores the route of the board in progress. Boards are rebuilt from their spec, and restore validates the saved route against the current rules.

## Performance

Generation runs off the UI isolate through `PuzzleService`. Identical requests share one build, a bounded cache keeps the last 24 boards, one prefetch runs at a time and never delays a request, and unwanted prefetches are cancelled by killing their isolate. Star thresholds come from the board's profile, so no UI path generates or solves anything. `levelOneBoard` is the one board built on first use; it is a small open board.

Measure with `dart run tool/benchmark_puzzles.dart`. The timings depend on the host. Attempts, solver nodes and the fallback rate do not.

## Validation

- `flutter test` covers the rules, the solver against the independent reference, soundness of the logic engine on random boards, every archetype, determinism, scheduling and the service. It also covers the catalogue: record and pack round trips, corrupt files, signatures, downloads, the production pipeline and the app's use of packs.
- The campaign is validated by producing it. `validate_catalogue produce` accepts a level only if its candidate passes every gate in [catalogue-production.md](catalogue-production.md#what-is-checked), including exact band, no redundant part and no repeat anywhere in the catalogue, and reports every level it cannot build. `verify-packs` checks the finished packs again from scratch.
- CI produces and verifies a small development catalogue with the same tool, to test the pipeline. It never produces production levels. It also validates 30 days of Daily and 10 Time Attack runs (`validate_catalogue modes`).
- `validate_catalogue audit` audits the run-time generator over a level range, with fallback and variant counts. It is for the generator that Daily and Time Attack use.
- `dart run tool/compare_generators.dart` measures two generators with the same tools.

A passing validation proves the boards are certified and varied. It does not prove they are fun. Play representative boards on a device before changing difficulty rules.

### Fallbacks, variants and repeats

- At run time a **fallback** makes a request easier (a lower band, dropped mechanics) or, last, numbers every cell. It is recorded in `PuzzleProfile.fallback`. Daily and Time Attack tolerate it so the player is never left without a board. **The catalogue has none**: a rejected candidate is replaced by another candidate of the same spec, and a level that cannot be built stays unresolved.
- A **variant** keeps the band, size and mechanics and changes how the board is built: another checkpoint style, then another wall archetype. `PuzzleProfile.variant` records it (the catalogue stores it too). It is not a downgrade.
- A **repeat** is a board equal to another's up to rotation or reflection. The generator cannot see other levels, so the catalogue tool keeps a global index and rejects a candidate that repeats an accepted board, or is too like one of the previous eight levels, and builds another. Published boards never change.

## Hints

The test helper `explainNextMove(puzzle, solution, route)` returns the technique that decides the next move from the board the player sees (the route so far, the clues and the mechanics), with a sentence and its tier. The hint button still reveals the next cells at the same price. Showing the explanation is the one integration left to build.

## Developer dashboard

Debug builds only. Dashboard → Puzzle generation lets you pick a band, archetype, size, checkpoint style and seed. It builds the board in an isolate and shows a report: the profile, technique counts, wall and mechanic relevance, solver statistics, rejection reasons, the board, the certified route and the first deductions. Level inspection shows the same report for any campaign level. It builds from the spec with the run-time generator, so for a campaign level it shows candidate 0 of the spec. The published board is the first candidate that passed the catalogue's gates and may be a later one; use `validate_catalogue inspect --level N` for the published board.
