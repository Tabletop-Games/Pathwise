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

/// Mechanic emblem with a vector fallback while the art is a placeholder.
class MechanicEmblem extends StatelessWidget {
  const MechanicEmblem(this.mechanic, {this.size = 32, super.key});
  final MechanicTutorial mechanic;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = switch (mechanic) {
      MechanicTutorial.walls => Icons.view_week_rounded,
      MechanicTutorial.ice => Icons.ac_unit_rounded,
      MechanicTutorial.gate => Icons.vpn_key_rounded,
      MechanicTutorial.portal => Icons.radio_button_checked_rounded,
    };
    return SemanticAssetImage(
      semanticAssetForMechanic(mechanic),
      size: size,
      fallback: Icon(icon, size: size * .8, color: context.palette.route),
    );
  }
}

/// An isolated practice session: its controller never writes a player attempt.
class MechanicTutorialView extends StatefulWidget {
  const MechanicTutorialView({
    required this.mechanic,
    required this.onAcknowledge,
    super.key,
  });
  final MechanicTutorial mechanic;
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
    final result = game.begin(cell);
    if (result) setState(() {});
    return result;
  }

  @override
  void step(int cell) {
    if (game.step(cell) != RouteEdit.none) setState(() {});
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
  void rejectHaptic() => context.read<AppModel>().haptic.error();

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
            ? 'Great! You routed around the wall. Now complete the puzzle.'
            : rejected
            ? 'Go around the wall through the tiles below.'
            : 'Try to cross the wall to the right.',
      ),
      MechanicTutorial.ice => (
        'Ice',
        'Ice carries the path straight ahead until it reaches a normal tile.',
        mechanicDemonstrated
            ? 'Great! Ice carries your path forward automatically. Now complete the puzzle.'
            : 'Enter the ice tile to the right.',
      ),
      MechanicTutorial.gate => (
        'Keys and gates',
        'Collect the key before passing the locked gate.',
        mechanicDemonstrated
            ? 'Great! You unlocked the gate with the key. Now complete the puzzle.'
            : rejected
            ? 'Collect the key below, then reach the gate.'
            : 'Try the locked gate to the right.',
      ),
      MechanicTutorial.portal => (
        'Portals',
        'Enter one portal to come out of the other.',
        mechanicDemonstrated
            ? 'Great! Portals warp your path across the board. Now complete the puzzle.'
            : 'Enter the portal to the right.',
      ),
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('New mechanic'),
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
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxBoard = math.min(
                (constraints.maxWidth - 32).clamp(0.0, 360.0),
                (constraints.maxHeight - 230).clamp(180.0, 360.0),
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Row(
                    children: [
                      MechanicEmblem(widget.mechanic, size: 40),
                      const SizedBox(width: GameTokens.spaceSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(title, style: GameText.title(palette)),
                            ),
                            const SizedBox(height: 4),
                            Text(explanation, style: GameText.body(palette)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Center(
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
                  const SizedBox(height: 14),
                  // Fixed minimum height keeps the board and buttons from
                  // jumping when the instruction text changes length.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 72),
                    child: Center(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          complete ? 'Well done!' : instruction,
                          textAlign: TextAlign.center,
                          style: GameText.heading(palette).copyWith(
                            color: complete ? palette.route : palette.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  GameButton(
                    label: busy ? 'Saving…' : 'Continue',
                    onPressed: complete && !busy ? () => done(false) : null,
                  ),
                  const SizedBox(height: GameTokens.spaceXs),
                  GameButton(
                    label: 'Restart demo',
                    icon: Icons.restart_alt_rounded,
                    variant: GameButtonVariant.secondary,
                    onPressed: busy ? null : () => setState(reset),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
