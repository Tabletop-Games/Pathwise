import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/game_controller.dart';
import '../logic/level_one.dart';
import '../logic/mechanic_tutorials.dart';
import '../logic/puzzle.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'components/puzzle_board.dart';
import 'components/tutorial_guide_card.dart';
import 'mechanic_tutorial_view.dart';

Future<void> openLevelOneDemo(BuildContext context) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const _LevelOneDemo()));

class _LevelOneDemo extends StatefulWidget {
  const _LevelOneDemo();

  @override
  State<_LevelOneDemo> createState() => _LevelOneDemoState();
}

class _LevelOneDemoState extends State<_LevelOneDemo>
    implements BoardControls, RejectionControls {
  bool _saving = false;
  bool _saved = false;

  Future<void> _saveSolve() async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await context.read<AppModel>().completeLevelOneFromDemo();
    if (mounted) {
      setState(() {
        _saving = false;
        _saved = saved;
      });
    }
  }

  static final _board = levelOneBoard;
  GameController _game = GameController(_board);

  @override
  List<int> get path => _game.path;
  @override
  int get tip => _game.tip;
  @override
  int get nextCheckpoint => _game.nextCheckpoint;
  @override
  bool get complete => _game.complete;
  @override
  int? get hintCell => complete ? null : _board.solution[_game.length];

  @override
  bool canStep(int cell) => cell == hintCell && _game.canStep(cell);

  @override
  bool begin(int cell) {
    if (!path.contains(cell) && !canStep(cell)) return false;
    if (!context.read<AppModel>().beginPracticeStroke(_game, cell)) {
      return false;
    }
    setState(() {});
    return true;
  }

  @override
  void step(int cell) {
    final route = path;
    if ((canStep(cell) ||
            (route.length > 1 && cell == route[route.length - 2])) &&
        context.read<AppModel>().stepPracticeStroke(_game, cell)) {
      if (_game.complete) {
        _saveSolve();
      }
      setState(() {});
    }
  }

  @override
  RejectedMove? rejectionFor(int cell) {
    if (complete ||
        cell == tip ||
        (_game.length > 1 && cell == path[_game.length - 2]))
      return null;
    final issue = _game.rejectionFor(cell);
    if (issue != null || canStep(cell)) return issue;
    // A legal puzzle move can still leave the guided route.
    return (reason: MoveRejection.checkpoint, from: tip, target: cell);
  }

  @override
  void rejectHaptic() => context.read<AppModel>().rejectHaptic();

  @override
  void end() => _game.end();

  @override
  void tap(int cell) {
    if (begin(cell)) end();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.select((AppModel model) => model.theme);
    final palette = BoardPalette.palettes[theme]!;
    final started = _game.length > 1;
    final instruction = complete && !_saved
        ? (_saving
              ? 'Saving your progress…'
              : 'Your progress couldn’t be saved.')
        : complete
        ? 'Every tile covered!'
        : started
        ? 'Keep dragging to the outlined tile.'
        : 'Start at 1 and drag to the outlined tile.';
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        title: const Text('How to play'),
        actions: [
          if (!complete)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  GameTokens.minTouch,
                  GameTokens.minTouch,
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Skip'),
            ),
        ],
      ),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = math.min(
                (constraints.maxWidth - 32).clamp(0.0, 420.0),
                (constraints.maxHeight * 0.68).clamp(160.0, 420.0),
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  TutorialGuideCard(
                    title: complete
                        ? (_saved ? 'Level 1 solved!' : 'Route complete')
                        : 'Draw one continuous route',
                    explanation: 'Cover every tile and visit the numbered checkpoints in order.',
                    instruction: instruction,
                    palette: palette,
                    illustration: PathIcon(
                      PathGlyph.route,
                      size: 40,
                      color: palette.route,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox.square(
                      dimension: side,
                      child: PuzzleBoard(
                        model: this,
                        puzzle: _board.puzzle,
                        palette: palette,
                        showNextCheckpoint: false,
                        tipStyle: context.watch<AppModel>().equippedTip,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (complete && !_saved) ...[
                    if (!_saving)
                      GameButton(label: 'Try again', onPressed: _saveSolve),
                  ] else if (complete) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PathIcon(PathGlyph.party, color: palette.accent),
                        const SizedBox(width: GameTokens.spaceXs),
                        Flexible(
                          child: Text(
                            'Nicely done. You are ready for the Journey.',
                            textAlign: TextAlign.center,
                            style: GameText.label(palette),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: GameTokens.spaceSm),
                    GameButton(
                      label: 'Done',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ] else ...[
                    Semantics(
                      label: 'Drag back along your route to undo a move.',
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          PathIcon(
                            PathGlyph.undo,
                            size: 18,
                            color: palette.muted,
                          ),
                          const SizedBox(width: GameTokens.spaceXs),
                          Text(
                            'Drag back to undo',
                            style: GameText.caption(palette),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: GameTokens.spaceSm),
                    GameButton(
                      label: 'Restart demo',
                      icon: PathGlyph.replay,
                      variant: GameButtonVariant.secondary,
                      onPressed: started
                          ? () => setState(() => _game = GameController(_board))
                          : null,
                    ),
                  ],
                  if (context
                      .watch<AppModel>()
                      .acknowledgedMechanics
                      .isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Practice mechanics',
                      style: GameText.heading(palette),
                    ),
                    const SizedBox(height: 6),
                    for (final mechanic in MechanicTutorial.values)
                      if (context
                          .read<AppModel>()
                          .acknowledgedMechanics
                          .contains(mechanic.id))
                        ListTile(
                          leading: MechanicEmblem(mechanic, size: 28),
                          title: Text(switch (mechanic) {
                            MechanicTutorial.walls => 'Walls',
                            MechanicTutorial.ice => 'Ice',
                            MechanicTutorial.gate => 'Keys and gates',
                            MechanicTutorial.portal => 'Portals',
                          }),
                          trailing: const PathIcon(PathGlyph.replay),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (routeContext) => MechanicTutorialView(
                                mechanic: mechanic,
                                onAcknowledge: (_) async {
                                  Navigator.of(routeContext).pop();
                                  return true;
                                },
                              ),
                            ),
                          ),
                        ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
