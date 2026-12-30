import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'package:provider/provider.dart';

import '../../logic/game_controller.dart';
import '../../logic/level_one.dart';
import '../../logic/puzzle.dart';
import '../../logic/tip_tracker.dart';
import '../../model/app_model.dart';
import '../../model/app_themes.dart';
import '../../model/path_tips.dart';
import '../../model/theme_mastery.dart';
import '../../model/user_preferences.dart';
import '../../ui/art/game_assets.dart';
import '../../ui/game_components.dart';
import '../../ui/game_ui.dart';
import '../../ui/path_icon.dart';
import '../../ui/theme_scene.dart';
import 'tip_art.dart';

part 'board_feedback.dart';
part 'board_pieces.dart';

const tileCorner = .17;
const tileExtent = .94;

/// The tile face is inset from the cell boundary on both axes.
double boardFrameRadius(double cellSize, double padding) =>
    GameTokens.outerRadius(
      tileCorner * cellSize,
      padding + (1 - tileExtent) * cellSize / 2,
    );

/// Isolate collectible artwork from the equipped theme's inherited inlay.
/// Grid tiles are snapshots, never a grid of running animations.
class ThemeThumbnail extends StatelessWidget {
  const ThemeThumbnail(this.theme, {this.tip = PathTip.classic, super.key});
  final PathwiseTheme theme;
  final PathTip tip;

  @override
  Widget build(BuildContext context) {
    final stage = context.select<AppModel?, ThemeStage>(
      (model) => model?.themeStyle(theme) ?? ThemeStage.original,
    );
    final board = LevelOneBoardPreview(
      palette: BoardPalette.palettes[theme]!,
      tip: tip,
    );
    if (stage == ThemeStage.original) return ThemeScene.withoutInlay(board);
    return Semantics(
      label: stage.title,
      child: ThemeScene(
        theme: theme,
        stage: stage,
        preview: true,
        thumbnail: true,
        child: FractionallySizedBox(
          widthFactor: .88,
          heightFactor: .88,
          child: Center(child: board),
        ),
      ),
    );
  }
}

class LevelOneBoardPreview extends StatelessWidget {
  const LevelOneBoardPreview({
    required this.palette,
    this.tip = PathTip.classic,
    super.key,
  });

  final PathTip tip;

  final BoardPalette palette;
  static final _board = levelOneBoard;

  /// One stable prefix of the actual Level 1 solution, shared by all themes.
  static VerifiedPuzzle get board => _board;
  static final List<int> previewRoute = () {
    final solution = _board.solution;
    final middle = (solution.length / 2).round();
    final candidates = [middle, middle - 1, middle + 1];
    final count = candidates.firstWhere(
      (length) =>
          length > 1 &&
          length < solution.length &&
          _board.puzzle.numbers[solution[length - 1]] == 0,
      orElse: () => middle,
    );
    return List<int>.unmodifiable(solution.take(count));
  }();

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Partially solved Level 1 board',
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: _BoardPainter(
          inlay: ThemeScene.inlayOf(context),
          puzzle: _board.puzzle,
          palette: palette,
          tipStyle: tip,
          showTip: true,
          route: previewRoute,
          hint: null,
          next:
              1 +
              previewRoute
                  .where((cell) => _board.puzzle.numbers[cell] != 0)
                  .length,
          complete: false,
        ),
      ),
    ),
  );
}

class PuzzleBoard extends StatefulWidget {
  const PuzzleBoard({
    required this.model,
    required this.puzzle,
    required this.palette,
    this.tipStyle = PathTip.classic,
    this.showNextCheckpoint = true,
    super.key,
  });

  final PathTip tipStyle;
  final bool showNextCheckpoint;
  final BoardControls model;
  final Puzzle puzzle;
  final BoardPalette palette;

  @override
  State<PuzzleBoard> createState() => _PuzzleBoardState();
}

class _PuzzleBoardState extends State<PuzzleBoard>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _rejection = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final AnimationController _checkpointPulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _missedPulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _completePulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    animationBehavior: AnimationBehavior.preserve,
  );
  int? _pulsedCheckpointCell;
  RejectedMove? _rejectedMove;
  Set<(int, int)> _highlightedWalls = const {};
  int? _attemptFrom;
  int? _attemptTarget;
  int? _rejectedCell;

  String? _attemptPath;

  void _showRejection(int cell) {
    final controls = widget.model;
    if (controls is! RejectionControls || controls.tip == null) return;
    final rejectionControls = controls as RejectionControls;
    final issue = rejectionControls.rejectionFor(cell);
    if (issue == null ||
        issue.reason == MoveRejection.adjacency ||
        cell == _rejectedCell)
      return;
    _rejectedCell = cell;
    _rejectedMove = issue;
    _highlightedWalls = issue.reason == MoveRejection.wall
        ? _connectedWalls(widget.puzzle, issue.from, issue.target)
        : const {};
    _attemptFrom = controls.tip;
    _attemptTarget = cell;
    _attemptPath = controls.path.join(',');
    rejectionControls.rejectHaptic();
    _rejection.forward(from: 0);
  }

  late final _cueClock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  _BoardCue? _cue;

  void _signal(_CueKind kind, int cell, {int? other, Offset? outward}) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _cue = _BoardCue(kind, cell, other, outward);
    _cueClock.duration = Duration(
      milliseconds: kind == _CueKind.portal ? 520 : 380,
    );
    _cueClock.forward(from: 0);
  }

  void _attempt(int cell) {
    final controls = widget.model;
    final from = controls.tip;
    if (cell == _rejectedCell) return;
    _showRejection(cell);
    final before = controls.path.length;
    controls.step(cell);
    final tip = controls.tip;
    if (tip == from || tip == null || from == null) return;
    _clearRejection();
    final route = controls.path;
    final puzzle = widget.puzzle;
    if (controls.complete) {
      _signal(_CueKind.finish, tip);
    } else if (route.length < before) {
      // Never trace a straight line across a portal when undoing a jump.
      _signal(_CueKind.rewind, from, other: cell);
    } else {
      for (var i = before; i < route.length; i++) {
        final added = route[i];
        if (puzzle.isPortalJump(route[i - 1], added)) {
          _signal(_CueKind.portal, route[i - 1], other: added);
          return;
        }
        if (added == puzzle.gate?.$1) {
          _signal(_CueKind.unlock, added, other: puzzle.gate!.$2);
          return;
        }
        if (added == puzzle.gate?.$2) {
          _signal(_CueKind.pass, added);
          return;
        }
      }
      if (puzzle.iceTiles.contains(cell)) {
        _signal(_CueKind.slide, from, other: tip);
      }
    }
  }

  void _clearRejection() {
    _rejection.stop();
    _rejection.value = 0;
    _rejectedMove = null;
    _highlightedWalls = const {};
    _rejectedCell = null;
    _attemptPath = null;
  }

  /// Transient picture of the tip while a finger is down. Never persisted.
  final _visual = ValueNotifier<TipVisual?>(null);

  /// Smoothed visual tip position and elastic scale driven by a damped physical spring.
  final _animatedVisual = ValueNotifier<({Offset tip, double scale})?>(null);
  Ticker? _springTicker;
  Duration? _lastTick;
  Offset? _springTip;
  Offset _springVel = Offset.zero;
  double _springScale = 1.0;
  double _springScaleVel = 0.0;
  TipVisual? _springTarget;
  int? _lastRouteLen;

  /// Set only while the tip retracts along the trail, so the board redraws
  /// the route up to the tip. Forward drags never repaint the board layer.
  final _trim = ValueNotifier<({int cell, Offset tip})?>(null);
  late TipTracker _tracker = _newTracker();

  @override
  void initState() {
    super.initState();
    _lastRouteLen = widget.model.path.length;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _springTicker?.stop();
      _lastTick = null;
    } else if (_springTarget != null &&
        _springTicker != null &&
        !_springTicker!.isActive) {
      _springTicker!.start();
    }
  }

  void _pulseTip({required bool checkpoint, required bool retract}) {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _springScaleVel = retract
        ? -3.6
        : checkpoint
        ? 5.2
        : 2.6;
    _springTarget ??= TipTracker.rest(
      widget.puzzle,
      widget.model.path,
      checkpointLead: tipLead(widget.tipStyle),
    );
    _springTip ??= _springTarget!.tip;
    _springTicker ??= createTicker(_onSpringTick);
    if (!_springTicker!.isActive) {
      _lastTick = null;
      _springTicker!.start();
    }
  }

  void _driveSpring(
    TipVisual target, {
    bool snap = false,
    bool snapTip = false,
  }) {
    _springTarget = target;
    final reduced = mounted && MediaQuery.disableAnimationsOf(context);
    if (snap || reduced || _springTip == null) {
      _springTip = target.tip;
      _springVel = Offset.zero;
      if (reduced) {
        _springScale = 1.0;
        _springScaleVel = 0.0;
      }
      _animatedVisual.value = (tip: target.tip, scale: _springScale);
      if (reduced || _springScaleVel.abs() < 0.01) {
        _springTicker?.stop();
        _lastTick = null;
      }
      return;
    }
    if (snapTip) {
      _springTip = target.tip;
      _animatedVisual.value = (tip: _springTip!, scale: _springScale);
      // Drag position is direct. Only pulses and release need a ticker.
      return;
    }
    _springTicker ??= createTicker(_onSpringTick);
    if (!_springTicker!.isActive) {
      _lastTick = null;
      _springTicker!.start();
    }
  }

  void _onSpringTick(Duration elapsed) {
    final target = _springTarget;
    if (target == null || _springTip == null) {
      _springTicker?.stop();
      return;
    }
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.001, 0.05);

    // Sub-step integration keeps the underdamped spring unconditionally stable
    // across 60Hz, 90Hz, and 120Hz displays.
    const subSteps = 2;
    final h = dt / subSteps;
    const posStiffness = 440.0;
    const posDamping = 42.0;
    const scaleStiffness = 480.0;
    const scaleDamping = 21.0;

    for (var s = 0; s < subSteps; s++) {
      if (_pointer == null) {
        final disp = _springTip! - target.tip;
        final acc = (-disp * posStiffness) - (_springVel * posDamping);
        _springVel += acc * h;
        _springTip = _springTip! + _springVel * h;
      } else {
        _springTip = target.tip;
      }
      final scaleDisp = _springScale - 1.0;
      final scaleAcc =
          (-scaleDisp * scaleStiffness) - (_springScaleVel * scaleDamping);
      _springScaleVel += scaleAcc * h;
      _springScale = (_springScale + _springScaleVel * h).clamp(0.84, 1.24);
    }

    final settledPos =
        _pointer != null ||
        ((_springTip! - target.tip).distance < 0.0015 &&
            _springVel.distance < 0.015);
    final settledScale =
        (_springScale - 1.0).abs() < 0.002 && _springScaleVel.abs() < 0.015;

    if (settledPos && settledScale) {
      _springTip = target.tip;
      _springVel = Offset.zero;
      _springScale = 1.0;
      _springScaleVel = 0.0;
      _animatedVisual.value = _pointer == null
          ? null
          : (tip: target.tip, scale: 1.0);
      _springTicker?.stop();
      _lastTick = null;
    } else {
      _animatedVisual.value = (tip: _springTip!, scale: _springScale);
    }
  }

  TipTracker _newTracker() => TipTracker(
    tipRadius: tipRadiusOf(widget.tipStyle),
    checkpointLead: tipLead(widget.tipStyle),
  );
  int? _pointer;
  Offset? _previous;

  bool _canEnterCell(int cell) {
    final model = widget.model;
    return model.canStep(cell) &&
        (model is! RejectionControls ||
            (model as RejectionControls).rejectionFor(cell) == null);
  }

  void _track(Offset position, {bool snap = false}) {
    final controls = widget.model;
    final route = controls.path;
    final prevCell = _visual.value?.cell;
    final visual = _tracker.update(
      puzzle: widget.puzzle,
      route: route,
      pointer: position,
      canEnter: _canEnterCell,
    );
    final isPortalJump =
        prevCell != null && widget.puzzle.isPortalJump(prevCell, visual.cell);
    _visual.value = visual;
    _driveSpring(visual, snap: snap || isPortalJump, snapTip: _pointer != null);
    final trim = visual.trim ? (cell: visual.cell, tip: visual.tip) : null;
    if (trim?.cell != _trim.value?.cell || trim?.tip != _trim.value?.tip) {
      _trim.value = trim;
    }
  }

  void _settle({bool springToRest = false}) {
    _tracker.reset();
    _visual.value = null;
    _trim.value = null;
    if (springToRest &&
        mounted &&
        !MediaQuery.disableAnimationsOf(context) &&
        _springTip != null &&
        widget.model.path.isNotEmpty &&
        !widget.model.complete) {
      final rest = TipTracker.rest(
        widget.puzzle,
        widget.model.path,
        checkpointLead: tipLead(widget.tipStyle),
      );
      // Release velocity can carry the tip past its resting point.
      _springVel = Offset.zero;
      _driveSpring(rest, snap: false, snapTip: false);
      return;
    }
    _springTicker?.stop();
    _lastTick = null;
    _springTarget = null;
    _springTip = null;
    _springVel = Offset.zero;
    _springScale = 1.0;
    _springScaleVel = 0.0;
    _animatedVisual.value = null;
  }

  int get _size => widget.puzzle.size;

  int? _cell(Offset point) {
    if (point.dx < 0 ||
        point.dy < 0 ||
        point.dx >= _size ||
        point.dy >= _size) {
      return null;
    }
    return point.dy.floor() * _size + point.dx.floor();
  }

  void _down(PointerDownEvent event, double side) {
    if (_pointer != null) return;
    final position = event.localPosition / side;
    final cell = _cell(position);
    if (cell == null) return;
    _rejectedCell = null;
    final controls = widget.model;
    if (!controls.path.contains(cell) &&
        controls is RejectionControls &&
        (controls as RejectionControls).rejectionFor(cell) != null) {
      _showRejection(cell);
      return;
    }
    if (!widget.model.begin(cell)) {
      _showRejection(cell);
      return;
    }
    _pointer = event.pointer;
    _rejectedCell = null;
    _previous = position;
    _track(position, snap: true);
  }

  void _move(PointerMoveEvent event, double side) {
    if (_pointer != event.pointer) return;
    final target = event.localPosition / side;
    var start = _previous!;
    if (_cell(start) == null && _cell(target) != null) {
      // Resume at the actual edge intersection. Clamping both coordinates
      // would invent moves along the rim while the finger is off the board.
      double entry(double a, double b) {
        if (a < 0) return -a / (b - a);
        if (a >= _size) return (_size - a) / (b - a);
        return 0;
      }

      final t = math.max(
        entry(start.dx, target.dx),
        entry(start.dy, target.dy),
      );
      start = Offset.lerp(start, target, math.min(1.0, t + 1e-8))!;
    }
    final delta = target - start;
    // Keep a small commitment zone on both sides of a seam. Only the
    // traversal cursor waits there. The visual tip follows the raw pointer.
    final inset = math.min(.09, 5 / side);
    var cursor = target;
    // Inspect boundary crossings in geometric order so fast drags can cross
    // multiple cells in one event without skipping cells or fabricating turns.
    if (_cell(start) != null) {
      var x = start.dx.floor();
      var y = start.dy.floor();
      final xDirection = delta.dx.sign.toInt();
      final yDirection = delta.dy.sign.toInt();
      final xStep = delta.dx == 0 ? double.infinity : 1 / delta.dx.abs();
      final yStep = delta.dy == 0 ? double.infinity : 1 / delta.dy.abs();
      var tx = delta.dx == 0
          ? double.infinity
          : ((x + (xDirection > 0 ? 1 : 0)) - start.dx) / delta.dx;
      var ty = delta.dy == 0
          ? double.infinity
          : ((y + (yDirection > 0 ? 1 : 0)) - start.dy) / delta.dy;
      final endCell = _cell(target);
      while (math.min(tx, ty) <= 1 && y * _size + x != endCell) {
        // A corner hit supplies no orthogonal direction.
        if ((tx - ty).abs() < 1e-8) break;
        final prior = y * _size + x;
        final horizontal = tx < ty;
        if (horizontal) {
          x += xDirection;
          tx += xStep;
        } else {
          y += yDirection;
          ty += yStep;
        }
        if (x < 0 || y < 0 || x >= _size || y >= _size) {
          if (prior == widget.model.tip) {
            _signal(
              _CueKind.edge,
              prior,
              outward: horizontal
                  ? Offset(xDirection.toDouble(), 0)
                  : Offset(0, yDirection.toDouble()),
            );
          }
          break;
        }
        if (prior != widget.model.tip) continue;
        final next = y * _size + x;
        if (next == endCell) {
          final direction = horizontal ? xDirection : yDirection;
          final edge = (horizontal ? x : y) + (direction < 0 ? 1 : 0);
          final depth =
              ((horizontal ? target.dx : target.dy) - edge) * direction;
          if (depth < inset) {
            // Resume on the original side, even if the next event crosses
            // several cells. Never defer intermediate crossings in a swipe.
            final inside = edge - direction * 1e-6;
            cursor = horizontal
                ? Offset(inside, target.dy)
                : Offset(target.dx, inside);
            break;
          }
        }
        _attempt(next);
      }
    }
    // Overshooting the wall or skimming back along its edge is one impact.
    final from = _attemptFrom;
    if (_rejectedCell != null && from != null && _cell(target) == from) {
      final offset = target - TipTracker.centerOf(widget.puzzle, from);
      final normal =
          TipTracker.centerOf(widget.puzzle, _rejectedCell!) -
          TipTracker.centerOf(widget.puzzle, from);
      if (offset.dx * normal.dx + offset.dy * normal.dy < .5 - inset * 2) {
        _clearRejection();
      }
    }
    _previous = cursor;
    _track(target);
  }

  void _up(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _previous = null;
    _settle(springToRest: true);
    widget.model.end();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _springTicker?.dispose();
    _animatedVisual.dispose();
    _visual.dispose();
    _trim.dispose();
    _cueClock.dispose();
    _rejection.dispose();
    _checkpointPulse.dispose();
    _missedPulse.dispose();
    _completePulse.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PuzzleBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final route = widget.model.path;
    if (widget.model.complete ||
        route.isEmpty ||
        route.last != widget.puzzle.finish ||
        MediaQuery.disableAnimationsOf(context)) {
      if (!_missedPulse.isDismissed) _missedPulse.reset();
    } else if (_missedPulse.isDismissed) {
      _missedPulse.forward();
    }
    if (oldWidget.tipStyle != widget.tipStyle) {
      _tracker = _newTracker();
      _settle();
    }
    if (oldWidget.puzzle != widget.puzzle) {
      _cueClock.stop();
      _cue = null;
      _pointer = null;
      _previous = null;
      _settle();
      _lastRouteLen = widget.model.path.length;
      _pulsedCheckpointCell = null;
      _checkpointPulse.stop();
      _checkpointPulse.value = 0;
      _completePulse.stop();
      _completePulse.value = 0;
    } else {
      final path = widget.model.path;
      final tipCell = path.isNotEmpty ? path.last : null;
      // A hint or undo can move the route while the released tip is settling.
      // Discard its old position before painting against the new route end.
      if (_pointer == null &&
          _springTarget != null &&
          _springTarget!.cell != tipCell) {
        _settle();
      }
      final isNewCheckpoint =
          tipCell != null &&
          widget.puzzle.numbers[tipCell] != 0 &&
          tipCell != widget.puzzle.start &&
          tipCell != _pulsedCheckpointCell;
      if (_lastRouteLen != null &&
          path.length != _lastRouteLen! &&
          (_pointer != null || path.length > _lastRouteLen!) &&
          !widget.model.complete) {
        _pulseTip(
          checkpoint: isNewCheckpoint,
          retract: path.length < _lastRouteLen!,
        );
      }
      _lastRouteLen = path.length;
      if (isNewCheckpoint && !MediaQuery.disableAnimationsOf(context)) {
        _pulsedCheckpointCell = tipCell;
        _checkpointPulse.forward(from: 0);
      }
      if (widget.model.complete &&
          _completePulse.status == AnimationStatus.dismissed &&
          !MediaQuery.disableAnimationsOf(context)) {
        _completePulse.forward(from: 0);
      }
    }
    if (oldWidget.puzzle != widget.puzzle ||
        widget.model.complete ||
        (_rejectedMove != null &&
            widget.model.path.join(',') != _attemptPath)) {
      _clearRejection();
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final path = model.path;
    final visited = path.toSet();
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth / _size;
        return RawGestureDetector(
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                  (_) {},
                ),
          },
          child: Listener(
            key: const ValueKey('puzzle-grid'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) => _down(event, side),
            onPointerMove: (event) => _move(event, side),
            onPointerUp: _up,
            onPointerCancel: _up,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  key: const ValueKey('board-layer'),
                  child: CustomPaint(
                    painter: _BoardPainter(
                      inlay: ThemeScene.inlayOf(context),
                      puzzle: widget.puzzle,
                      palette: widget.palette,
                      tipStyle: widget.tipStyle,
                      route: path,
                      hint: model.hintCell,
                      showNextCheckpoint: widget.showNextCheckpoint,
                      next: model.nextCheckpoint,
                      complete: model.complete,
                      rejection: _rejection,
                      rejectedMove: () => _rejectedMove,
                      highlightedWalls: () => _highlightedWalls,
                      trim: _trim,
                      cueClock:
                          widget.puzzle.gate != null ||
                              widget.puzzle.portal != null
                          ? _cueClock
                          : null,
                      cue: () => _cue,
                      checkpointPulse: _checkpointPulse,
                      pulsedCheckpointCell: () => _pulsedCheckpointCell,
                      completePulse: _completePulse,
                      missedPulse: _missedPulse,
                      reducedMotion: MediaQuery.disableAnimationsOf(context),
                    ),
                  ),
                ),
                if (!model.complete)
                  RepaintBoundary(
                    key: const ValueKey('pointer-layer'),
                    child: CustomPaint(
                      painter: _TipPainter(
                        puzzle: widget.puzzle,
                        palette: widget.palette,
                        tipStyle: widget.tipStyle,
                        route: path,
                        cueClock: _cueClock,
                        cue: () => _cue,
                        visual: _visual,
                        animatedVisual: _animatedVisual,
                        rejection: _rejection,
                        rejectedMove: () => _rejectedMove,
                        reduced: MediaQuery.disableAnimationsOf(context),
                      ),
                    ),
                  ),
                RepaintBoundary(
                  key: const ValueKey('rejection-layer'),
                  child: CustomPaint(
                    painter: _RejectionPainter(
                      puzzle: widget.puzzle,
                      animation: _rejection,
                      cueClock: _cueClock,
                      cue: () => _cue,
                      next: model.nextCheckpoint,
                      issue: () => _rejectedMove,
                      attemptFrom: () => _attemptFrom,
                      attemptTarget: () => _attemptTarget,
                      routeColor: widget.palette.route,
                      tipColor: widget.palette.accent,
                      palette: widget.palette,
                      tipStyle: widget.tipStyle,
                      reducedMotion: MediaQuery.disableAnimationsOf(context),
                    ),
                  ),
                ),
                for (var cell = 0; cell < widget.puzzle.area; cell++)
                  Positioned(
                    left: (cell % _size) * side,
                    top: (cell ~/ _size) * side,
                    width: side,
                    height: side,
                    child: Semantics(
                      container: true,
                      button: true,
                      enabled:
                          !model.complete &&
                          (path.contains(cell) ||
                              model.canStep(cell) ||
                              (model is RejectionControls &&
                                  widget.puzzle.neighbors[path.last].contains(
                                    cell,
                                  ))),
                      onTap:
                          !model.complete &&
                              (path.contains(cell) ||
                                  model.canStep(cell) ||
                                  (model is RejectionControls &&
                                      widget.puzzle.neighbors[path.last]
                                          .contains(cell)))
                          ? () {
                              final rejection = model is RejectionControls
                                  ? (model as RejectionControls).rejectionFor(
                                      cell,
                                    )
                                  : null;
                              if (!path.contains(cell) && rejection != null) {
                                _rejectedCell = null;
                                _showRejection(cell);
                              } else {
                                model.tap(cell);
                              }
                            }
                          : null,
                      label: _label(cell, path, visited),
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _label(int cell, List<int> path, Set<int> visited) {
    final number = widget.puzzle.numbers[cell];
    final state = switch (cell) {
      _ when cell == widget.model.hintCell => ', hinted',
      _ when cell == path.last => ', route tip',
      _ when path.contains(cell) => ', visited',
      _ => '',
    };
    final label = number == 0 ? '' : ', checkpoint $number';
    final mechanics = _marksAt(widget.puzzle, cell, visited)
        .map(
          (mark) => switch (mark.kind) {
            _TileMark.key => 'key',
            _TileMark.lockedGate => 'locked gate',
            _TileMark.openGate => 'unlocked gate',
            _TileMark.portal => 'portal',
            _TileMark.ice => 'ice',
          },
        )
        .map((text) => ', $text')
        .join();
    return 'Row ${cell ~/ _size + 1}, column ${cell % _size + 1}$label$mechanics$state';
  }
}

enum _TileMark { key, lockedGate, openGate, portal, ice }

typedef _Mark = ({_TileMark kind});
_Mark _mark(_TileMark kind) => (kind: kind);

Iterable<_Mark> _marksAt(Puzzle puzzle, int cell, Set<int> visited) sync* {
  if (puzzle.gate case (final key, final gate)) {
    if (cell == key && !visited.contains(key)) yield _mark(_TileMark.key);
    if (cell == gate)
      yield _mark(
        visited.contains(key) ? _TileMark.openGate : _TileMark.lockedGate,
      );
  }
  if (puzzle.portalPartner(cell) != null) yield _mark(_TileMark.portal);
  if (puzzle.iceTiles.contains(cell)) yield _mark(_TileMark.ice);
}

void _paintTile(
  Canvas canvas,
  Offset center,
  BoardPalette palette,
  List<_Mark> marks, {
  Color? inlay,
  bool visited = false,
  bool checkpoint = false,
  double opening = 1,
  double impact = 0,
  double phase = 0,
  double rejectionTint = 0,
}) {
  final base = Color.lerp(
    visited ? palette.covered : palette.tile,
    palette.rejection,
    rejectionTint * .48,
  )!;
  final dark = marks.isNotEmpty && base.computeLuminance() < .25;
  Color hue(_TileMark kind) => switch (kind) {
    _TileMark.key || _TileMark.lockedGate || _TileMark.openGate =>
      dark ? const Color(0xffffd46b) : const Color(0xff854b00),
    _TileMark.portal =>
      dark ? const Color(0xff70e3d5) : const Color(0xff087b78),
    _TileMark.ice => dark ? const Color(0xff93d4ff) : const Color(0xff2469a5),
  };
  final highContrast = palette == BoardPalette.palettes[PathwiseTheme.signal];
  final topColor = Color.lerp(
    base,
    Colors.white,
    highContrast ? .04 : (palette.dark ? .09 : .23),
  )!;
  final bottomColor = Color.lerp(
    base,
    Colors.black,
    highContrast ? .06 : (palette.dark ? .14 : .065),
  )!;
  final tile = RRect.fromRectAndRadius(
    Rect.fromCenter(center: center, width: tileExtent, height: tileExtent),
    const Radius.circular(tileCorner),
  );
  final painted = !highContrast && _slab(canvas, center, base, palette);
  canvas.save();
  if (!painted) {
    canvas.clipRRect(tile);
    canvas.drawRect(
      tile.outerRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            topColor,
            base,
            bottomColor,
            highContrast
                ? bottomColor
                : Color.lerp(bottomColor, Colors.black, .12)!,
          ],
          stops: const [0, .48, .945, .96],
        ).createShader(tile.outerRect),
    );
    canvas.drawRRect(
      tile.deflate(.0125),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: highContrast ? .14 : (palette.dark ? .11 : .34),
            ),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45],
        ).createShader(tile.outerRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .025,
    );
  }
  if (inlay != null) {
    final rim = tile.deflate(.054);
    canvas.drawRRect(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .021
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white,
            inlay,
            Color.lerp(inlay, Colors.black, .58)!,
            inlay,
            Colors.white,
          ],
        ).createShader(tile.outerRect),
    );
    if (!highContrast && !visited && !checkpoint && marks.isEmpty) {
      canvas.drawRRect(
        rim.deflate(.021),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              inlay.withValues(alpha: .22),
              Colors.white.withValues(alpha: .13),
              Colors.transparent,
              inlay.withValues(alpha: .16),
            ],
            stops: const [0, .46, .47, 1],
          ).createShader(tile.outerRect),
      );
    }
  }
  for (final (index, mark) in marks.indexed) {
    final color = hue(mark.kind);
    final single = marks.length == 1;
    final horizontal = marks.length == 2;
    final offset = single
        ? Offset.zero
        : horizontal
        ? Offset(index == 0 ? -.215 : .215, 0)
        : Offset(index.isEven ? -.215 : .215, index < 2 ? -.215 : .215);
    final area = single
        ? tile.outerRect
        : Rect.fromCenter(
            center: center + offset,
            width: horizontal ? .43 : .41,
            height: horizontal ? .90 : .41,
          );
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, const Radius.circular(.12)),
      Paint()..color = color.withValues(alpha: .075),
    );
    canvas.save();
    final motifOffset = switch (mark.kind) {
      _TileMark.key when single && checkpoint => const Offset(0, -.32),
      _ => Offset.zero,
    };
    final origin = center + offset + motifOffset;
    canvas.translate(origin.dx, origin.dy);
    if (!single) {
      canvas.scale(.47);
    } else if (checkpoint && mark.kind == _TileMark.key) {
      canvas.scale(.57);
    } else {
      canvas.scale(.82);
    }
    if (!highContrast &&
        _piece(canvas, mark.kind, opening, impact, phase, visited)) {
      canvas.restore();
      continue;
    }
    final ink = Paint()
      ..color = color.withValues(alpha: .78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .037
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (mark.kind) {
      case _TileMark.key:
        canvas.rotate(-math.pi / 4);
        canvas.drawCircle(const Offset(-.18, 0), .12, ink);
        canvas.drawLine(const Offset(-.06, 0), const Offset(.30, 0), ink);
        for (final x in [.16, .27]) {
          canvas.drawLine(Offset(x, 0), Offset(x, .105), ink);
        }
      case _TileMark.lockedGate:
      case _TileMark.openGate:
        final open = mark.kind == _TileMark.openGate;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-.35, -.025, .35, .35),
            const Radius.circular(.06),
          ),
          ink,
        );
        canvas.drawPath(
          Path()
            ..moveTo(-.29, -.03)
            ..lineTo(-.29, -.13)
            ..cubicTo(-.29, -.45, .29, -.45, .29, -.13)
            ..lineTo(.29, open ? -.15 : -.03),
          ink,
        );
        canvas.drawCircle(const Offset(0, .115), .026, ink);
      case _TileMark.portal:
        final portal = Rect.fromCircle(center: Offset.zero, radius: .34);
        canvas.drawArc(portal, .16, math.pi - .32, false, ink);
        canvas.drawArc(portal, math.pi + .16, math.pi - .32, false, ink);
        // The portal centre would otherwise peek out from the route as a
        // triangle while the tip leaves this visited tile.
        if (!visited) {
          final diamond = Path()
            ..moveTo(0, -.14)
            ..lineTo(.14, 0)
            ..lineTo(0, .14)
            ..lineTo(-.14, 0)
            ..close();
          canvas.drawPath(diamond, ink..style = PaintingStyle.fill);
        }
      case _TileMark.ice:
        for (var ray = 0; ray < 6; ray++) {
          canvas.save();
          canvas.rotate(ray * math.pi / 3);
          canvas.drawLine(Offset.zero, const Offset(0, -.34), ink);
          canvas.drawLine(const Offset(0, -.21), const Offset(-.09, -.28), ink);
          canvas.drawLine(const Offset(0, -.21), const Offset(.09, -.28), ink);
          canvas.restore();
        }
    }
    canvas.restore();
  }
  canvas.restore();
  if (painted) return;
  canvas.drawRRect(
    tile.deflate(.008),
    Paint()
      ..color = Color.lerp(
        base,
        palette.ink,
        palette.dark ? .18 : .14,
      )!.withValues(alpha: highContrast ? .55 : .42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .02,
  );
}

(Offset, Offset) _wallEndpoints(Offset a, Offset b, {double halfLength = .5}) {
  final delta = b - a;
  final midpoint = (a + b) / 2;
  final halfSegment = Offset(-delta.dy, delta.dx) * halfLength;
  return (midpoint - halfSegment, midpoint + halfSegment);
}

Set<(int, int)> _connectedWalls(Puzzle puzzle, int from, int target) {
  final walls = puzzle.walls;
  final hit = walls.contains((from, target)) ? (from, target) : (target, from);
  if (!walls.contains(hit)) return const {};

  Offset center(int cell) =>
      Offset(cell % puzzle.size + .5, cell ~/ puzzle.size + .5);

  // Use full grid edges even when the painter shortens an isolated line.
  final endpoints = {
    for (final wall in walls)
      wall: _wallEndpoints(center(wall.$1), center(wall.$2)),
  };
  final incident = <Offset, List<(int, int)>>{};
  for (final MapEntry(key: wall, value: (start, end)) in endpoints.entries) {
    (incident[start] ??= []).add(wall);
    (incident[end] ??= []).add(wall);
  }

  final connected = {hit};
  final pending = [hit];
  while (pending.isNotEmpty) {
    final (start, end) = endpoints[pending.removeLast()]!;
    for (final endpoint in [start, end]) {
      final neighbors = incident.remove(endpoint);
      if (neighbors == null) continue;
      for (final wall in neighbors) {
        if (connected.add(wall)) pending.add(wall);
      }
    }
  }
  return connected;
}

void _paintWall(
  Canvas canvas,
  Offset a,
  Offset b,
  BoardPalette palette, {
  bool continuous = false,
}) {
  final (start, end) = _wallEndpoints(a, b, halfLength: continuous ? .50 : .44);
  if (palette == BoardPalette.palettes[PathwiseTheme.signal]) {
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = palette.ink
        ..strokeWidth = .087
        ..strokeCap = StrokeCap.round,
    );
  } else {
    _masonry(canvas, start, end, palette);
  }
}

class BoardRulesButton extends StatelessWidget {
  const BoardRulesButton({
    super.key,
    required this.puzzle,
    required this.palette,
  });
  final Puzzle puzzle;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final rules = [
      if (puzzle.walls.isNotEmpty)
        (
          'Walls',
          'A thick line blocks the shared edge.',
          const <List<_Mark>>[],
        ),
      if (puzzle.gate != null)
        (
          'Keys and gates',
          'Collect the gold key to open the matching lock.',
          [
            [_mark(_TileMark.key)],
            [_mark(_TileMark.lockedGate)],
            [_mark(_TileMark.openGate)],
          ],
        ),
      if (puzzle.portal != null)
        (
          'Portals',
          'Enter one portal ring to come out of the other.',
          [
            [_mark(_TileMark.portal)],
            [_mark(_TileMark.portal)],
          ],
        ),
      if (puzzle.iceTiles.isNotEmpty)
        (
          'Ice',
          'Slide straight through the ice until you reach a regular tile.',
          [
            [_mark(_TileMark.ice)],
          ],
        ),
    ];
    if (rules.isEmpty) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => showGameDialog<void>(
        context,
        builder: (dialog) => GameDialog(
          title: 'Board rules',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (title, description, marks) in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GameCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        SizedBox(
                          width: (marks.isEmpty ? 2 : marks.length) * 36,
                          height: 36,
                          child: CustomPaint(
                            key: ValueKey('rule-sample-$title'),
                            painter: _RuleSample(palette, marks),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: GameText.heading(palette)),
                              Text(description, style: GameText.body(palette)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          actions: [
            GameButton(
              label: 'Done',
              expand: false,
              onPressed: () => Navigator.pop(dialog),
            ),
          ],
        ),
      ),
      style: TextButton.styleFrom(
        backgroundColor: palette.surface,
        foregroundColor: palette.ink,
        minimumSize: const Size(GameTokens.minTouch, GameTokens.minTouch),
      ),
      icon: const PathIcon(PathGlyph.help, size: 18),
      label: const Text('Board rules'),
    );
  }
}

class _RuleSample extends CustomPainter {
  _RuleSample(this.palette, this.marks)
    : super(repaint: GameAssetCache.instance);
  final BoardPalette palette;
  final List<List<_Mark>> marks;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.height);
    if (marks.isEmpty) {
      const a = Offset(.5, .5);
      const b = Offset(1.5, .5);
      _paintTile(canvas, a, palette, const []);
      _paintTile(canvas, b, palette, const []);
      _paintWall(canvas, a, b, palette);
    } else {
      for (final (index, tile) in marks.indexed) {
        _paintTile(canvas, Offset(index + .5, .5), palette, tile);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RuleSample oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.marks != marks;
}

class _BoardPainter extends CustomPainter {
  final Color? inlay;
  _BoardPainter({
    this.inlay,
    required this.puzzle,
    required this.palette,
    required this.route,
    required this.hint,
    required this.next,
    required this.complete,
    this.tipStyle = PathTip.classic,
    this.rejection,
    this.rejectedMove,
    this.highlightedWalls,
    this.trim,
    this.cueClock,
    this.cue,
    this.checkpointPulse,
    this.pulsedCheckpointCell,
    this.completePulse,
    this.missedPulse,
    this.showTip = false,
    this.showNextCheckpoint = true,
    this.reducedMotion = false,
  }) : visited = route.toSet(),
       super(
         repaint: Listenable.merge([
           GameAssetCache.instance,
           if (rejection != null) rejection,
           if (trim != null) trim,
           if (cueClock != null) cueClock,
           if (checkpointPulse != null) checkpointPulse,
           if (completePulse != null) completePulse,
           if (missedPulse != null) missedPulse,
         ]),
       );

  /// Present only while the tip retracts along the trail.
  final ValueNotifier<({int cell, Offset tip})?>? trim;
  final AnimationController? cueClock;
  final _BoardCue? Function()? cue;
  final AnimationController? checkpointPulse;
  final int? Function()? pulsedCheckpointCell;
  final AnimationController? completePulse;
  final AnimationController? missedPulse;

  /// The static preview paints its own tip. Live boards use the tip layer.
  final bool showTip;
  final bool showNextCheckpoint;

  final Puzzle puzzle;
  final BoardPalette palette;
  final PathTip tipStyle;
  final List<int> route;
  final int? hint;
  final int next;
  final Set<int> visited;
  final bool complete;
  final AnimationController? rejection;
  final RejectedMove? Function()? rejectedMove;
  final Set<(int, int)> Function()? highlightedWalls;
  final bool reducedMotion;

  Offset _center(int cell) =>
      Offset(cell % puzzle.size + .5, cell ~/ puzzle.size + .5);

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width / puzzle.size;
    canvas.save();
    canvas.scale(side);
    final fill = Paint();
    final move = rejection?.isAnimating == true ? rejectedMove?.call() : null;
    final progress = rejection?.value ?? 0;
    final pulse = (1 - progress).clamp(0.0, 1.0);
    final target = move == null || move.reason == MoveRejection.wall
        ? null
        : (move.reason == MoveRejection.ice ||
                  (move.reason == MoveRejection.portal &&
                      puzzle.portalPartner(move.from) != null)
              ? move.from
              : move.target);
    final active = !reducedMotion && cueClock?.isAnimating == true
        ? cue?.call()
        : null;
    final phase = active == null ? 0.0 : cueClock!.value;
    final recoil = math.sin(progress * math.pi * 4) * pulse;
    // Yield once in the direction of impact, then settle in place.
    var nudge = Offset.zero;
    if (!reducedMotion && move != null && target != null) {
      final axis = _center(move.target) - _center(move.from);
      final phase = math.min(1.0, progress * 1.6);
      final amount =
          math.sin(phase * math.pi * 2) *
          (1 - phase) *
          math.min(.045, 3 / side);
      if (axis.distance > 0) nudge = axis / axis.distance * amount;
    }
    for (var cell = 0; cell < puzzle.area; cell++) {
      final tile = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: _center(cell),
          width: tileExtent,
          height: tileExtent,
        ),
        const Radius.circular(tileCorner),
      );
      canvas.save();
      if (cell == target) canvas.translate(nudge.dx, nudge.dy);
      _paintTile(
        canvas,
        _center(cell),
        palette,
        _marksAt(puzzle, cell, visited).toList(),
        inlay: inlay,
        visited: visited.contains(cell),
        checkpoint: puzzle.numbers[cell] != 0,
        opening: active?.kind == _CueKind.unlock
            ? Curves.easeOutBack.transform(phase)
            : 1,
        impact: cell == target && !reducedMotion ? recoil : 0,
        phase: active?.kind == _CueKind.portal
            ? 1 - Curves.easeInOut.transform(phase)
            : 0,
        rejectionTint: cell == target ? pulse * .64 : 0,
      );
      if (cell == target &&
          (reducedMotion ||
              palette == BoardPalette.palettes[PathwiseTheme.signal])) {
        canvas.drawRRect(
          tile.deflate(.025),
          Paint()
            ..color = palette.rejection.withValues(alpha: pulse * .72)
            ..strokeWidth = .045
            ..style = PaintingStyle.stroke,
        );
      }
      canvas.restore();
      if (!complete && route.last == puzzle.finish && !visited.contains(cell)) {
        final t = reducedMotion ? 0.0 : missedPulse?.value ?? 0.0;
        final glow = (1 - math.cos(4 * math.pi * t)) / 2;
        final area = tile.deflate(.02);
        canvas.save();
        canvas.clipRRect(area);
        canvas.drawRRect(
          area,
          Paint()
            ..color = const Color(0xffffd477)
                .withValues(alpha: .38 + .42 * glow),
        );
        final stripe = Paint()
          ..strokeWidth = .085
          ..color = const Color(0xfff69813).withValues(alpha: .45 + .35 * glow);
        for (double x = area.left - area.width; x < area.right; x += .21) {
          canvas.drawLine(
            Offset(x, area.bottom),
            Offset(x + area.height, area.top),
            stripe,
          );
        }
        canvas.restore();
        canvas.drawRRect(
          area,
          Paint()
            ..color = palette.dark
                ? const Color(0xffffcc66)
                : const Color(0xffa95305)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .035,
        );
      }
    }

    final glowingWalls = move?.reason == MoveRejection.wall
        ? highlightedWalls?.call()
        : null;
    final continuousWalls = puzzle.walls.length > 1;
    for (final wall in puzzle.walls) {
      final a = _center(wall.$1), b = _center(wall.$2);
      _paintWall(canvas, a, b, palette, continuous: continuousWalls);
      if (glowingWalls?.contains(wall) == true) {
        final (start, end) = _wallEndpoints(
          a,
          b,
          halfLength: continuousWalls ? .50 : .44,
        );
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = palette.rejection.withValues(alpha: pulse * .45)
            ..strokeWidth = .22
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .08),
        );
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = palette.rejection.withValues(alpha: pulse)
            ..strokeWidth = .105
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    final first = _center(route.first);
    final trimmed = trim?.value;
    final points = <Offset>[first];
    final portalJumpAt = <int>{};
    for (var i = 1; i < route.length; i++) {
      final cell = route[i];
      final point =
          trimmed != null && i == route.length - 1 && trimmed.cell == cell
          ? trimmed.tip
          : _center(cell);
      if (puzzle.isPortalJump(route[i - 1], cell)) {
        portalJumpAt.add(points.length);
      }
      points.add(point);
    }
    final stroke = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      if (portalJumpAt.contains(i)) {
        stroke.moveTo(points[i].dx, points[i].dy);
      } else {
        stroke.lineTo(points[i].dx, points[i].dy);
      }
    }
    final completeT = completePulse?.isAnimating == true && !reducedMotion
        ? math.sin(completePulse!.value * math.pi)
        : 0.0;
    if (completeT > 0) {
      canvas.drawPath(
        stroke,
        Paint()
          ..color = palette.accent.withValues(alpha: .28 * completeT)
          ..strokeWidth = .38 + .08 * completeT
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }
    _paintRoutePath(canvas, stroke, palette);
    if (hint case final cell?) {
      final point = _center(cell);
      final ring = Paint()
        ..color = palette.route
        ..style = PaintingStyle.stroke
        ..strokeWidth = .036;
      // Trace the next step without covering a numbered destination.
      final from = _center(route.last);
      final delta = point - from;
      if (delta.distance == 1) {
        for (final t in [.38, .52]) {
          canvas.drawCircle(
            from + delta * t,
            .043,
            Paint()..color = palette.route,
          );
        }
      }
      canvas.drawCircle(
        point,
        .34,
        Paint()..color = palette.route.withValues(alpha: .14),
      );
      canvas.drawCircle(point, .34, ring);
    }
    final pulsedCell = checkpointPulse?.isAnimating == true && !reducedMotion
        ? pulsedCheckpointCell?.call()
        : null;
    final cpWave = pulsedCell != null
        ? math.sin(checkpointPulse!.value * math.pi)
        : 0.0;
    for (final (index, cell) in puzzle.checkpoints.indexed) {
      final number = index + 1;
      final isVisited = visited.contains(cell);
      final position = _center(cell) + (cell == target ? nudge : Offset.zero);
      final highlighted = cell == hint || (!complete && cell == route.last);
      final pending = showNextCheckpoint && number == next && !highlighted;
      final cpScale = cell == pulsedCell ? 1.0 + 0.14 * cpWave : 1.0;
      if (cell == pulsedCell && cpWave > 0) {
        canvas.drawCircle(
          position,
          .275 * (1.0 + 0.36 * checkpointPulse!.value),
          Paint()
            ..color = palette.accent.withValues(
              alpha: 0.36 * (1 - checkpointPulse!.value),
            )
            ..style = PaintingStyle.stroke
            ..strokeWidth = .04,
        );
      }
      fill.color = highlighted
          ? palette.accent
          : (isVisited ? palette.route : palette.surface);
      if (palette != BoardPalette.palettes[PathwiseTheme.signal]) {
        canvas.drawCircle(
          position.translate(0, .025),
          .275 * cpScale,
          Paint()..color = Color.lerp(fill.color, Colors.black, .28)!,
        );
      }
      final r = .275 * cpScale;
      canvas.drawCircle(position, r, fill);
      if (palette != BoardPalette.palettes[PathwiseTheme.signal]) {
        _medallion(
          canvas,
          position,
          r,
          palette,
          fill.color,
          highlighted,
          isVisited,
        );
      }
      if (pending) {
        canvas.drawCircle(
          position,
          palette == BoardPalette.palettes[PathwiseTheme.signal] ? r : r * .93,
          Paint()
            ..color = palette.route
            ..strokeWidth = .034
            ..style = PaintingStyle.stroke,
        );
      }
      final text = TextPainter(
        text: TextSpan(
          text: '$number',
          style: TextStyle(
            fontFamily: 'Bricolage',
            fontSize: number >= 10 ? 29 : 34,
            fontWeight: FontWeight.w800,
            color: highlighted
                ? palette.onAccent
                : (isVisited ? palette.onRoute : palette.ink),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.scale(.01 * cpScale);
      text.paint(canvas, -Offset(text.width / 2, text.height / 2));
      canvas.restore();
      text.dispose();
    }
    if (showTip && !complete) {
      paintTip(
        canvas,
        puzzle,
        palette,
        tipStyle,
        TipTracker.rest(puzzle, route, checkpointLead: tipLead(tipStyle)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoardPainter oldDelegate) =>
      oldDelegate.inlay != inlay ||
      oldDelegate.puzzle != puzzle ||
      oldDelegate.palette != palette ||
      oldDelegate.tipStyle != tipStyle ||
      oldDelegate.showTip != showTip ||
      oldDelegate.showNextCheckpoint != showNextCheckpoint ||
      oldDelegate.trim != trim ||
      oldDelegate.next != next ||
      oldDelegate.hint != hint ||
      oldDelegate.complete != complete ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.rejection != rejection ||
      !identical(oldDelegate.route, route);
}

List<(Color, double)> _routeLayers(BoardPalette palette) {
  final highContrast = palette == BoardPalette.palettes[PathwiseTheme.signal];
  return [
    (palette.route.withValues(alpha: highContrast ? .10 : .16), .33),
    if (!highContrast) (Color.lerp(palette.route, Colors.black, .27)!, .264),
    (palette.route, highContrast ? .25 : .235),
  ];
}

void _paintRoutePath(
  Canvas canvas,
  Path path,
  BoardPalette palette, {
  StrokeCap cap = StrokeCap.round,
}) {
  for (final (color, width) in _routeLayers(palette)) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = cap
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }
}

void _paintRouteLine(
  Canvas canvas,
  Offset start,
  Offset end,
  BoardPalette palette, {
  StrokeCap cap = StrokeCap.round,
  bool avoidStartOverlap = false,
}) {
  final layers = _routeLayers(palette);
  for (final (index, (color, width)) in layers.indexed) {
    canvas.save();
    if (avoidStartOverlap && index < layers.length - 1) {
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Rect.fromLTWH(-1, -1, 10, 10))
          ..addOval(Rect.fromCircle(center: start, radius: width / 2)),
      );
    }
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = cap,
    );
    canvas.restore();
  }
}

/// How far ahead of a checkpoint centre a cosmetic tip rests. Classic keeps
/// its highlighted-disc treatment and needs no lead.
double tipLead(PathTip style) => 0;

/// Tip radius in cells. One size on every cell; checkpoints do not shrink it.
double tipRadiusOf(PathTip style) => style == PathTip.classic ? .1685 : .22;

/// Paints the leading segment and the tip in board units. The canvas is
/// already scaled so one unit is one cell.
void paintTip(
  Canvas canvas,
  Puzzle puzzle,
  BoardPalette palette,
  PathTip style,
  TipVisual v, {
  Offset? drawTip,
  double tipScale = 1.0,
}) {
  final tipPos = drawTip ?? v.tip;
  final checkpoint = puzzle.numbers[v.cell] != 0;
  // Any tip on a checkpoint is the highlighted disc itself.
  if (checkpoint && v.extension <= .275) {
    return;
  }
  final extVec = tipPos - v.center;
  final extDist = extVec.distance;
  if (extDist > 0.01 && !v.trim) {
    final unit = extVec / extDist;
    // On a checkpoint start at the rim so the number is never covered.
    final start = checkpoint ? v.center + unit * .275 : v.center;
    if (!checkpoint || extDist > .275) {
      _paintRouteLine(
        canvas,
        start,
        tipPos,
        palette,
        cap: StrokeCap.butt,
        avoidStartOverlap: !checkpoint,
      );
    }
  }
  paintPathTip(canvas, tipPos, tipRadiusOf(style) * tipScale, style, palette);
}

/// The tip and its leading segment. Pointer motion repaints only this layer.
class _TipPainter extends CustomPainter {
  _TipPainter({
    required this.puzzle,
    required this.palette,
    required this.tipStyle,
    required this.route,
    required this.cueClock,
    required this.cue,
    required this.visual,
    required this.animatedVisual,
    required this.rejection,
    required this.rejectedMove,
    required this.reduced,
  }) : super(
         repaint: Listenable.merge([
           if (puzzle.portal != null) cueClock,
           visual,
           animatedVisual,
           rejection,
           GameAssetCache.instance,
         ]),
       );

  final Puzzle puzzle;
  final BoardPalette palette;
  final PathTip tipStyle;
  final List<int> route;
  final AnimationController cueClock;
  final _BoardCue? Function() cue;
  final ValueNotifier<TipVisual?> visual;
  final ValueNotifier<({Offset tip, double scale})?> animatedVisual;
  final AnimationController rejection;
  final RejectedMove? Function() rejectedMove;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    // The rejection layer draws the tip only while an active rejection animates.
    if (rejection.isAnimating &&
        !reduced &&
        (rejectedMove()?.reason == MoveRejection.checkpoint ||
            rejectedMove()?.reason == MoveRejection.finish))
      return;
    final v =
        visual.value ??
        TipTracker.rest(puzzle, route, checkpointLead: tipLead(tipStyle));
    final anim = reduced ? null : animatedVisual.value;
    canvas.save();
    canvas.scale(size.width / puzzle.size);
    final jump = cueClock.isAnimating && !reduced ? cue() : null;
    if (jump?.kind == _CueKind.portal &&
        jump!.other == v.cell &&
        v.extension < .04 &&
        puzzle.numbers[v.cell] == 0) {
      // A moving finger always wins over the handoff animation.
      final t = cueClock.value;
      if (t < .70) {
        final entering = t < .29;
        final progress = entering ? t / .29 : (t - .29) / .41;
        final scale = entering
            ? 1 - Curves.easeIn.transform(progress)
            : Curves.easeOutBack.transform(progress);
        final center = TipTracker.centerOf(
          puzzle,
          entering ? jump.cell : v.cell,
        );
        if (scale > .015)
          paintPathTip(
            canvas,
            center,
            tipRadiusOf(tipStyle) * scale,
            tipStyle,
            palette,
          );
        canvas.restore();
        return;
      }
    }
    var position = anim?.tip ?? v.tip;
    var scale = anim?.scale ?? 1.0;
    final hit = rejection.isAnimating && !reduced ? rejectedMove() : null;
    if (hit?.reason == MoveRejection.wall && hit!.from == v.cell && !v.trim) {
      final normal = TipTracker.centerOf(puzzle, hit.target) - v.center;
      final d = position - v.center;
      final reach = d.dx * normal.dx + d.dy * normal.dy;
      if (reach > 0) {
        final phase = math.min(1.0, rejection.value * 2.5);
        final kick = math.sin(math.pi * phase) * (1 - phase);
        final limit = puzzle.numbers[v.cell] == 0 ? .115 : .045;
        position -= normal * math.min(reach, limit * kick);
        scale = math.min(scale, 1.0) - .19 * kick;
      }
    }
    paintTip(
      canvas,
      puzzle,
      palette,
      tipStyle,
      v,
      drawTip: position,
      tipScale: scale,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TipPainter old) =>
      old.puzzle != puzzle ||
      old.palette != palette ||
      old.tipStyle != tipStyle ||
      old.reduced != reduced ||
      !listEquals(old.route, route);
}

/// Paints transient feedback above the board without changing hit testing or
/// the authoritative route. The notifier repaints only this overlay.
class _RejectionPainter extends CustomPainter {
  _RejectionPainter({
    required this.puzzle,
    required this.animation,
    required this.issue,
    required this.cueClock,
    required this.cue,
    required this.next,
    required this.attemptFrom,
    required this.attemptTarget,
    required this.routeColor,
    required this.tipColor,
    required this.palette,
    required this.tipStyle,
    required this.reducedMotion,
  }) : super(
         repaint: Listenable.merge([
           animation,
           cueClock,
           GameAssetCache.instance,
         ]),
       );
  final Puzzle puzzle;
  final AnimationController animation;
  final AnimationController cueClock;
  final _BoardCue? Function() cue;
  final int next;
  final RejectedMove? Function() issue;
  final int? Function() attemptFrom, attemptTarget;
  final Color routeColor, tipColor;
  final BoardPalette palette;
  final PathTip tipStyle;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (reducedMotion) return;
    final effects = _BoardEffects(
      canvas,
      puzzle,
      palette,
      size.width / puzzle.size,
    );
    if (cueClock.isAnimating) cue()?.paint(effects, cueClock.value);
    final move = issue();
    final origin = attemptFrom(), destination = attemptTarget();
    if (move == null ||
        origin == null ||
        destination == null ||
        !animation.isAnimating)
      return;
    final side = size.width / puzzle.size;
    Offset center(int cell) => Offset(
      (cell % puzzle.size + .5) * side,
      (cell ~/ puzzle.size + .5) * side,
    );
    final from = center(origin), to = center(destination);
    final t = animation.value;
    if (move.reason == MoveRejection.wall) {
      // A glint splits along the struck face. Use the actual wall, which
      // can be several tiles from the finger after a forced ice slide.
      final a = center(move.from), b = center(move.target);
      final contact = (a + b) / 2;
      final axis = (b - a) / side;
      final tangent = Offset(-axis.dy, axis.dx);
      final phase = Curves.easeOutCubic.transform(math.min(1.0, t * 1.55));
      final stroke = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (side * .038).clamp(1.6, 4.0)
        ..color = Colors.white.withValues(alpha: 1 - phase * phase);
      for (final sign in [-1, 1]) {
        final direction = tangent * (sign * side);
        canvas.drawLine(
          contact + direction * (.34 * phase),
          contact + direction * (.13 + .27 * phase),
          stroke,
        );
      }
      return;
    }
    effects.blocked(move, next, t);
    if (move.reason != MoveRejection.checkpoint &&
        move.reason != MoveRejection.finish)
      return;
    final segment = t < .18
        ? Curves.easeOut.transform(t / .18)
        : t < .44
        ? 1 - Curves.easeInOut.transform((t - .18) / .26)
        : t < .66
        ? 0.16 * math.sin(((t - .44) / .22) * math.pi)
        : 0.0;
    // Stop short of the destination number.
    final distance = puzzle.numbers[destination] != 0 ? .72 : 1.0;
    final checkpoint = puzzle.numbers[origin] != 0;
    final end = segment * distance;
    final classic = tipStyle == PathTip.classic;
    final lead = tipLead(tipStyle);
    final travel = checkpoint ? math.max(end, lead) : end;
    final endPoint = Offset.lerp(from, to, travel)!;
    final rim = checkpoint ? .275 : 0.0;
    if (travel > rim && !(classic && checkpoint && end <= .275)) {
      canvas.save();
      canvas.scale(side);
      _paintRouteLine(
        canvas,
        Offset.lerp(from, to, rim)! / side,
        endPoint / side,
        palette,
        cap: checkpoint ? StrokeCap.butt : StrokeCap.round,
      );
      canvas.restore();
    }
    if (checkpoint && end <= .275) return;
    canvas.save();
    canvas.scale(side);
    paintPathTip(
      canvas,
      endPoint / side,
      tipRadiusOf(tipStyle),
      tipStyle,
      palette,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RejectionPainter oldDelegate) =>
      oldDelegate.puzzle != puzzle ||
      oldDelegate.next != next ||
      oldDelegate.routeColor != routeColor ||
      oldDelegate.tipColor != tipColor ||
      oldDelegate.tipStyle != tipStyle ||
      oldDelegate.palette != palette ||
      oldDelegate.reducedMotion != reducedMotion;
}
