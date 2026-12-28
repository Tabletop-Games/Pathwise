import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/game_controller.dart';
import '../logic/mechanic_tutorials.dart';
import '../logic/puzzle.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import 'components/puzzle_board.dart';
import 'components/tutorial_guide_card.dart';

/// The illustrated emblem for a mechanic taught on the practice board.
class MechanicEmblem extends StatelessWidget {
  const MechanicEmblem(this.mechanic, {this.size = 32, super.key});
  final MechanicTutorial mechanic;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SemanticAssetImage(semanticAssetForMechanic(mechanic), size: size);
  }
}

/// An isolated practice session: its controller never writes a player attempt.
class MechanicTutorialView extends StatefulWidget {
  const MechanicTutorialView({
    required this.mechanic,
    required this.onAcknowledge,
    this.biome,
    super.key,
  });
  final MechanicTutorial mechanic;
  final BiomeKind? biome;
  final Future<bool> Function(bool skipped) onAcknowledge;

  @override
  State<MechanicTutorialView> createState() => _MechanicTutorialViewState();
}

class _MechanicTutorialViewState extends State<MechanicTutorialView>
    implements BoardControls, RejectionControls {
  late GameController game;
  bool rejected = false;
  bool busy = false;

  Puzzle get board => game.puzzle;
  @override
  List<int> get path => game.path;
  @override
  int get tip => game.tip;
  @override
  int? get hintCell => null;
  @override
  int get nextCheckpoint => game.nextCheckpoint;
  @override
  bool get complete => game.complete;

  /// Whether the player has demonstrated the target mechanic on the board.
  /// Distinct from [complete], which requires solving the full puzzle.
  bool get mechanicDemonstrated => switch (widget.mechanic) {
    MechanicTutorial.walls => complete || path.contains(4),
    MechanicTutorial.gate => complete || (path.contains(3) && path.contains(1)),
    MechanicTutorial.ice => complete || (path.contains(1) && path.contains(2)),
    MechanicTutorial.portal =>
      complete || (path.contains(1) && path.contains(8)),
  };

  @override
  void initState() {
    super.initState();
    reset();
  }

  void reset() {
    final puzzle = switch (widget.mechanic) {
      MechanicTutorial.walls => Puzzle(3, [0, 8], walls: [(0, 1)]),
      MechanicTutorial.ice => Puzzle(3, [0, 8], iceTiles: [1]),
      MechanicTutorial.gate => Puzzle(3, [0, 8], gate: (3, 1)),
      MechanicTutorial.portal => Puzzle(3, [0, 2], portal: (1, 8)),
    };
    game = GameController(VerifiedPuzzle(puzzle, const []));
    rejected = false;
  }

  @override
  bool canStep(int cell) => game.canStep(cell);
  @override
  bool begin(int cell) {
    final result = context.read<AppModel>().beginPracticeStroke(game, cell);
    if (result) setState(() {});
    return result;
  }

  @override
  void step(int cell) {
    if (context.read<AppModel>().stepPracticeStroke(game, cell))
      setState(() {});
  }

  @override
  void end() {
    game.end();
  }

  @override
  void tap(int cell) {
    if (begin(cell)) end();
  }

  @override
  RejectedMove? rejectionFor(int cell) {
    final issue = game.rejectionFor(cell);
    final expected = switch (widget.mechanic) {
      MechanicTutorial.walls => MoveRejection.wall,
      MechanicTutorial.gate => MoveRejection.gate,
      _ => null,
    };
    if (expected != null && issue?.reason == expected && !rejected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !rejected) setState(() => rejected = true);
      });
    }
    return issue;
  }

  @override
  void rejectHaptic() => context.read<AppModel>().rejectHaptic();

  Future<void> done(bool skipped) async {
    if (busy) return;
    setState(() => busy = true);
    var ok = false;
    try {
      ok = await widget.onAcknowledge(skipped);
    } finally {
      if (mounted && !ok) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save tutorial progress. Please try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BoardPalette.palettes[context.watch<AppModel>().theme]!;
    final (title, explanation, instruction) = switch (widget.mechanic) {
      MechanicTutorial.walls => (
        'Walls',
        'Walls block connections between tiles.',
        mechanicDemonstrated
            ? 'You found a way around. Finish the puzzle.'
            : rejected
            ? 'Go around the wall through the tiles below.'
            : 'Try to cross the wall to the right.',
      ),
      MechanicTutorial.ice => (
        'Ice',
        'Ice carries the path straight ahead until it reaches a normal tile.',
        mechanicDemonstrated
            ? 'Your path slid across the ice. Finish the puzzle.'
            : 'Enter the ice tile to the right.',
      ),
      MechanicTutorial.gate => (
        'Keys and gates',
        'Collect the key before passing the locked gate.',
        mechanicDemonstrated
            ? 'You opened the gate. Finish the puzzle.'
            : rejected
            ? 'Collect the key below, then reach the gate.'
            : 'Try the locked gate to the right.',
      ),
      MechanicTutorial.portal => (
        'Portals',
        'Enter one portal to come out of the other.',
        mechanicDemonstrated
            ? 'You made it through. Finish the puzzle.'
            : 'Enter the portal to the right.',
      ),
    };
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        title: Text('New mechanic', style: GameText.label(palette)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(GameTokens.minTouch, GameTokens.minTouch),
            ),
            onPressed: busy ? null : () => done(true),
            child: const Text('Skip tutorial'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: AtmosphericBackdrop(
        biome: widget.biome,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 640;
              final maxBoard = math.min(
                (constraints.maxWidth - 48).clamp(0.0, 360.0),
                (constraints.maxHeight - (compact ? 300 : 352)).clamp(
                  180.0,
                  360.0,
                ),
              );
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 400,
                      minHeight: math.max(0, constraints.maxHeight - 24),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TutorialGuideCard(
                          title: title,
                          explanation: explanation,
                          instruction: complete ? 'Well done!' : instruction,
                          palette: palette,
                          cueIcon: complete
                              ? Icons.check_circle_outline_rounded
                              : mechanicDemonstrated
                              ? Icons.flag_outlined
                              : rejected
                              ? Icons.south_rounded
                              : Icons.east_rounded,
                          illustration: MechanicEmblem(
                            widget.mechanic,
                            size: compact ? 52 : 86,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: GameCard(
                            padding: const EdgeInsets.all(8),
                            child: SizedBox.square(
                              dimension: maxBoard,
                              child: PuzzleBoard(
                                model: this,
                                puzzle: board,
                                palette: palette,
                                tipStyle: context.watch<AppModel>().equippedTip,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        GameCard(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 8,
                                ),
                                child: Text(
                                  complete
                                      ? 'Practice complete. Continue when you’re ready.'
                                      : 'Drag back along your route to undo a move.',
                                  textAlign: TextAlign.center,
                                  style: GameText.caption(palette),
                                ),
                              ),
                              const SizedBox(height: 4),
                              OverflowBar(
                                spacing: 8,
                                overflowSpacing: 8,
                                alignment: MainAxisAlignment.spaceEvenly,
                                overflowAlignment: OverflowBarAlignment.center,
                                children: [
                                  GameButton(
                                    label: 'Restart demo',
                                    icon: Icons.restart_alt_rounded,
                                    variant: GameButtonVariant.tertiary,
                                    compact: true,
                                    expand: false,
                                    onPressed: busy
                                        ? null
                                        : () => setState(reset),
                                  ),
                                  GameButton(
                                    label: busy ? 'Saving…' : 'Continue',
                                    icon: Icons.arrow_forward_rounded,
                                    expand: false,
                                    onPressed: complete && !busy
                                        ? () => done(false)
                                        : null,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
