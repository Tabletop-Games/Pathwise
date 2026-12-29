import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/game_state.dart';
import '../model/journey.dart';
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'components/chapter_reward_dialog.dart';
import 'game_navigation.dart';
import 'main_menu_view.dart';

part 'journey_landscape.dart';

/// A reverse, lazy route that builds only the rows around the viewport.
class CampaignJourneyView extends StatefulWidget {
  const CampaignJourneyView({super.key});

  static Future<void> prepare(BuildContext context) async {
    final chapter = chapterFor(context.read<AppModel>().highestUnlocked);
    await Future.wait([
      GameAssetCache.instance.preloadJourneyChapter(chapter),
      for (final path in const [
        'assets/art/journey/iso_platform_completed.png',
        'assets/art/journey/iso_platform_current.png',
        'assets/art/journey/iso_platform_locked.png',
      ])
        precacheImage(ResizeImage(AssetImage(path), width: 256), context),
      for (final path in const [
        'assets/art/journey/prop_signpost.webp',
        'assets/art/journey/iso_pedestal.png',
      ])
        precacheImage(AssetImage(path), context),
    ]);
  }

  @override
  State<CampaignJourneyView> createState() => _CampaignJourneyViewState();
}

class _CampaignJourneyViewState extends State<CampaignJourneyView>
    with SingleTickerProviderStateMixin {
  final _world = _WorldCache();
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  int? _gate;
  int? _offered;
  bool _opening = false;

  void _showGate() {
    final scroll = _scroll;
    if (scroll != null && scroll.hasClients) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  }

  Future<void> _unlock(int chapter) async {
    if (!mounted || _gate != chapter || _opening) return;
    _opening = true;
    _showGate();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!reduced) {
      try {
        await _reveal.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _gate = null;
      _opening = false;
      _lastFocusedLevel = context.read<AppModel>().highestUnlocked;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reveal.reset();
      _focusLevel(context.read<AppModel>().highestUnlocked);
    });
  }

  static const _slotsPerChapter = chapterSize + 2;

  ScrollController? _scroll;
  int? _lastFocusedLevel;
  int? _prefetchedChapter;
  int? _visibleChapter;
  static const _baseExtent = 98.0;
  double _extent = _baseExtent;

  // Keep subpixel precision in the scroll offset, including at large text sizes.
  static int _maxLevelForExtent(double extent) =>
      maxJourneyLevelForExtent(extent, slotsPerChapter: _slotsPerChapter);

  static int _slotForLevel(int level) => level + chapterFor(level) * 2;

  double _focusedOffset(int slot, double viewportHeight) =>
      math.max(0.0, (slot + 0.5) * _extent - viewportHeight * 0.34);

  void _focusLevel(int level) {
    _warmScenery(chapterFor(level));
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final viewportHeight =
        scroll.position.viewportDimension +
        MediaQuery.paddingOf(context).top +
        48;
    final target = _focusedOffset(
      _slotForLevel(math.min(level, _maxLevelForExtent(_extent))),
      viewportHeight,
    ).clamp(0.0, scroll.position.maxScrollExtent).toDouble();
    if (MediaQuery.disableAnimationsOf(context) ||
        (target - scroll.offset).abs() > viewportHeight * 2.5) {
      scroll.jumpTo(target);
    } else {
      scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _prefetchScenery() {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final center = scroll.offset + scroll.position.viewportDimension * .5;
    final chapter = math.max(
      0,
      (center / (_extent * _slotsPerChapter)).floor(),
    );
    _warmScenery(chapter);
    if (_visibleChapter != chapter) setState(() => _visibleChapter = chapter);
  }

  void _warmScenery(int chapter) {
    if (_prefetchedChapter == chapter) return;
    _prefetchedChapter = chapter;
    unawaited(GameAssetCache.instance.preloadJourneyChapter(chapter));
  }

  @override
  void initState() {
    super.initState();
    GameAssetCache.instance.retainJourney();
  }

  @override
  void dispose() {
    _reveal.dispose();
    _world.clear();
    GameAssetCache.instance.releaseJourney();
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final highContrast =
        model.theme == PathwiseTheme.signal ||
        MediaQuery.highContrastOf(context);
    final frontier = chapterFor(model.highestUnlocked);
    final previousChapter = frontier - 1;
    if (frontier > 0 &&
        model.highestUnlocked == frontier * chapterSize + 1 &&
        model.chapterReady(previousChapter)) {
      _gate = previousChapter;
    }
    final gate = _gate;
    if (gate != null && ModalRoute.isCurrentOf(context) == true) {
      if (model.chapterClaimed(gate) && !_opening) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _unlock(gate));
      } else if (_offered != gate && !model.storageError) {
        _offered = gate;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !model.chapterReady(gate) ||
              ModalRoute.isCurrentOf(context) != true)
            return;
          _showGate();
          showChapterReward(context, gate);
        });
      }
    }
    final highest = gate == null ? model.highestUnlocked : chapterEnd(gate);
    final limit = (chapterFor(highest) + 1) * _slotsPerChapter;
    final treasureCount = model.pendingChapterChests.length;

    if (_lastFocusedLevel != highest) _visibleChapter = null;
    final chapter = _visibleChapter ?? chapterFor(highest);
    final location = chapter == chapterFor(highest)
        ? 'Level $highest'
        : 'Chapter ${chapter + 1}';
    final clears = model.chapterClears(chapter);
    final insets = MediaQuery.paddingOf(context);

    final panel = palette.surface.withValues(alpha: highContrast ? 1 : .97);
    Widget control(Widget child) => Material(
      color: panel,
      shape: CircleBorder(side: BorderSide(color: palette.cardEdge)),
      elevation: 4,
      shadowColor: Colors.black54,
      child: child,
    );
    final controls = SafeArea(
      bottom: false,
      minimum: const EdgeInsets.symmetric(horizontal: 12),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (Navigator.canPop(context))
                  control(BackButton(color: palette.ink))
                else
                  const SizedBox(width: 48),
                const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    elevation: 5,
                    shadowColor: Colors.black54,
                    color: panel,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(color: palette.cardEdge),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 7, 14, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 7,
                            children: [
                              Text(
                                'Journey',
                                style: TextStyle(
                                  fontFamily: 'Bricolage',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.4,
                                  color: palette.ink,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                chapterName(chapter),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.mutedInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$location   ·   $clears / $chapterSize',
                            semanticsLabel:
                                'Chapter ${chapter + 1}, current level $highest, $clears of $chapterSize cleared',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GameText.numeric(
                              TextStyle(
                                fontSize: 12.5,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          LinearProgressIndicator(
                            value: clears / chapterSize,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(3),
                            color: palette.route,
                            backgroundColor: palette.quiet,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                control(
                  IconButton(
                    tooltip: 'Recenter on current level',
                    icon: PathIcon(PathGlyph.location, color: palette.ink),
                    onPressed: () => _focusLevel(highest),
                  ),
                ),
              ],
            ),
            if (treasureCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Material(
                  color: panel,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(20),
                  child: ListTile(
                    minTileHeight: 56,
                    leading: SemanticAssetImage(
                      SemanticAsset.treasureClosed,
                      size: 34,
                    ),
                    title: Text(
                      treasureCount == 1
                          ? 'Chapter treasure ready'
                          : '$treasureCount chapter treasures ready',
                      style: GameText.label(palette),
                    ),
                    trailing: Text('Claim', style: GameText.label(palette)),
                    onTap: () => showChapterTreasures(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: palette.surface,
        systemNavigationBarIconBrightness: palette.dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        bottomNavigationBar: const GameNavigation(tab: GameTab.journey),
        backgroundColor: palette.canvas,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final oldExtent = _extent;
                final scaler = MediaQuery.textScalerOf(context);
                _extent =
                    _baseExtent + math.max(0.0, scaler.scale(16) - 16) * 3;
                final refocus =
                    _lastFocusedLevel != null && _lastFocusedLevel != highest;
                _lastFocusedLevel = highest;
                final previous = _scroll;
                if (previous == null || refocus || oldExtent != _extent) {
                  final anchor = !refocus && previous?.hasClients == true
                      ? previous!.offset * _extent / oldExtent
                      : _focusedOffset(
                          _slotForLevel(
                            math.min(highest, _maxLevelForExtent(_extent)),
                          ),
                          constraints.maxHeight,
                        );
                  _scroll = ScrollController(
                    initialScrollOffset: anchor,
                    keepScrollOffset: false,
                  )..addListener(_prefetchScenery);
                  _warmScenery(chapterFor(highest));
                  if (previous != null) {
                    previous.removeListener(_prefetchScenery);
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => previous.dispose(),
                    );
                  }
                }
                return Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _JourneyWorldPainter(
                            cache: _world,
                            scroll: _scroll!,

                            extent: _extent,
                            palette: palette,
                            highContrast: highContrast,
                            highestUnlocked: highest,
                          ),
                        ),
                      ),
                    ),
                    // Keep the scenery edge to edge, but start the interactive
                    // layer below the system icons. The reverse list retains
                    // its bottom origin, so the trail and stops stay aligned.
                    Padding(
                      // Scaffold already ends the viewport at the navigation bar.
                      padding: EdgeInsets.only(top: insets.top + 48),
                      child: ListView.builder(
                        key: ObjectKey(_scroll),
                        padding: EdgeInsets.zero,
                        reverse: true,
                        physics: const ClampingScrollPhysics(),
                        itemCount: limit + 2,
                        scrollCacheExtent: ScrollCacheExtent.pixels(
                          _extent * 2,
                        ),
                        itemExtent: _extent,
                        controller: _scroll,
                        itemBuilder: (context, index) {
                          // Reserve the two rows above the chest. The clouds
                          // paint outside this clipped viewport, behind the HUD.
                          if (index >= limit) return const SizedBox.shrink();
                          return _buildStop(
                            context,
                            model,
                            palette,
                            highContrast,
                            index,
                          );
                        },
                      ),
                    ),
                    for (final top in [true, false])
                      Positioned(
                        left: 0,
                        right: 0,
                        top: top ? 0 : null,
                        bottom: top ? null : 0,
                        height: top ? insets.top + 44 : 12,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: top
                                    ? Alignment.topCenter
                                    : Alignment.bottomCenter,
                                end: top
                                    ? Alignment.bottomCenter
                                    : Alignment.topCenter,
                                colors: const [
                                  Color(0xad0d211e),
                                  Color(0x690d211e),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    AnimatedBuilder(
                      animation: _scroll!,
                      builder: (context, _) {
                        final scroll = _scroll!;
                        final offset = scroll.hasClients
                            ? scroll.offset
                            : scroll.initialScrollOffset;
                        final edge =
                            constraints.maxHeight - limit * _extent + offset;
                        if (edge <= 0) return const SizedBox.shrink();
                        // Bleed the artwork past the screen edge, above the terrain
                        // scrim. Keep the lock anchored to the playable viewport.
                        final inset = insets.top + 48 + 12;
                        final height = inset + 2 * _extent;
                        return Positioned(
                          left: 0,
                          right: 0,
                          height: height,
                          top: edge - height,
                          child: IgnorePointer(
                            child: AnnotatedRegion<SystemUiOverlayStyle>(
                              value:
                                  (palette.dark
                                          ? SystemUiOverlayStyle.light
                                          : SystemUiOverlayStyle.dark)
                                      .copyWith(
                                        statusBarColor: Colors.transparent,
                                        systemStatusBarContrastEnforced: false,
                                      ),
                              child: _CloudGate(
                                chapter: chapterFor(highest) + 1,
                                animation: _reveal,
                                palette: palette,
                                inset: inset,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    Positioned(top: 0, left: 0, right: 0, child: controls),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStop(
    BuildContext context,
    AppModel model,
    BoardPalette palette,
    bool highContrast,
    int index,
  ) {
    final chapter = index ~/ _slotsPerChapter;
    final position = index % _slotsPerChapter;
    final first = chapter * chapterSize + 1;
    final level = chapter * chapterSize + position;
    final isHeader = position == 0;
    final isTreasure = position == chapterSize + 1;
    final stopX = _routeX(index);
    final unlocked = model.canPlayLevel(
      isHeader
          ? first
          : isTreasure
          ? chapterEnd(chapter)
          : level,
    );

    if (isHeader) {
      return _ChapterHeaderStop(chapter: chapter, palette: palette);
    }
    if (isTreasure) {
      return _ChestStop(chapter, palette);
    }
    final id = PuzzleId.level(level);
    final result = model.result(id);
    return _JourneyNode(
      level: level,
      palette: palette,
      x: stopX,
      playable: unlocked,
      current: level == model.highestUnlocked,
      stars: result == null ? null : model.starsFor(id),
      onTap: unlocked
          ? () => openPuzzle(
              context,
              id,
              replay: result != null && !model.hasAttempt(id),
              fromJourney: true,
            )
          : () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text(
                      'Clear Level ${level - 1} first to unlock Level $level',
                    ),
                  ),
                );
            },
    );
  }
}

class _JourneyNode extends StatelessWidget {
  const _JourneyNode({
    required this.level,
    required this.palette,
    required this.x,
    required this.playable,
    required this.current,
    required this.stars,
    required this.onTap,
  });

  final int level;
  final BoardPalette palette;
  final double x;
  final bool playable;
  final bool current;
  final int? stars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final completed = stars != null;
    final stroke = current
        ? palette.onRoute
        : completed
        ? palette.route
        : palette.cardEdge;
    final fill = current
        ? palette.route
        : completed
        ? Color.lerp(palette.card, palette.route, palette.dark ? .20 : .14)!
        : playable
        ? palette.card
        : palette.quiet;
    final topColor = Color.lerp(fill, Colors.white, palette.dark ? .14 : .26)!;
    final skirtColor = Color.lerp(
      fill,
      Colors.black,
      palette.dark ? .38 : .26,
    )!;
    final ink = current
        ? palette.onRoute
        : playable
        ? palette.ink
        : palette.mutedInk;
    final semanticsLabel = current
        ? 'Level $level, current'
        : !playable
        ? 'Level $level, locked. Clear Level ${level - 1} to unlock'
        : completed
        ? 'Level $level, completed, $stars of 3 stars'
        : 'Level $level';
    final textScale = MediaQuery.textScalerOf(context).scale(20);
    final width = math.max(
      current ? 88.0 : 68.0,
      math.min(130.0, textScale * (level.toString().length * .56 + 1.45)),
    );
    final height = math.max(current ? 80.0 : 62.0, textScale + 26);
    final starSize = (15.5 + (textScale - 20).clamp(0.0, 8.0) * 0.35).clamp(
      14.0,
      18.0,
    );
    final highContrast =
        palette == BoardPalette.palettes[PathwiseTheme.signal] ||
        MediaQuery.highContrastOf(context);
    final platformAsset = current
        ? 'assets/art/journey/iso_platform_current.png'
        : !playable
        ? 'assets/art/journey/iso_platform_locked.png'
        : 'assets/art/journey/iso_platform_completed.png';
    final numberInk = highContrast
        ? ink
        : current
        ? Colors.white
        : playable
        ? const Color(0xFF1F2A24)
        : const Color(0xFFF2F5F8);

    return LayoutBuilder(
      builder: (context, constraints) {
        final widthAvailable = constraints.maxWidth;
        final center = widthAvailable * x;
        final nodeWidth = math.min(
          width,
          2.0 * math.min(center, widthAvailable - center) - 12,
        );
        final labelOnRight = x <= .5;
        final labelInset = labelOnRight ? center : widthAvailable - center;
        final tagStart = labelInset + nodeWidth / 2 + 8;
        final shape = RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        );

        return Stack(
          children: [
            if (current && widthAvailable - tagStart > 20)
              Positioned(
                left: labelOnRight ? tagStart : null,
                right: labelOnRight ? null : tagStart,
                top: 0,
                bottom: 0,
                width: math.min(110.0, widthAvailable - tagStart - 6),
                child: Align(
                  alignment: labelOnRight
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: fill,
                        shape: StadiumBorder(
                          side: BorderSide(color: stroke, width: 1.5),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Text(
                          'Current',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: GameText.caption(
                            palette,
                          ).copyWith(color: ink, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: center - nodeWidth / 2,
              top:
                  (constraints.maxHeight - height) / 2 -
                  (current
                      ? 2
                      : completed
                      ? 5
                      : 0),
              width: nodeWidth,
              height: height,
              child: Semantics(
                key: ValueKey('journey-level-$level'),
                button: true,
                label: semanticsLabel,
                hint: !playable ? 'Shows how to unlock this level' : null,
                excludeSemantics: true,
                onTap: onTap,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!highContrast)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            if (current)
                              const BoxShadow(
                                color: Color(0xafffe592),
                                blurRadius: 16,
                                spreadRadius: 5,
                              ),
                            const BoxShadow(
                              color: Color(0x67281409),
                              blurRadius: 7,
                              offset: Offset(1, 5),
                              spreadRadius: -3,
                            ),
                          ],
                        ),
                      ),
                    if (highContrast)
                      CustomPaint(
                        painter: _IsoPlatformPainter(
                          topColor: topColor,
                          bottomColor: fill,
                          skirtColor: skirtColor,
                          borderColor: stroke,
                          accentGlow: current ? palette.accent : null,
                          elevated: current,
                        ),
                      )
                    else
                      Image.asset(
                        platformAsset,
                        fit: BoxFit.fill,
                        cacheWidth: 256,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => CustomPaint(
                          painter: _IsoPlatformPainter(
                            topColor: topColor,
                            bottomColor: fill,
                            skirtColor: skirtColor,
                            borderColor: stroke,
                            accentGlow: current ? palette.accent : null,
                            elevated: current,
                          ),
                        ),
                      ),
                    Material(
                      type: MaterialType.transparency,
                      shape: shape,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onTap,
                        customBorder: shape,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(11, 3, 11, 12),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$level',
                                maxLines: 1,
                                style: GameText.numeric(
                                  TextStyle(
                                    color: numberInk,
                                    fontFamily: 'Bricolage',
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -.5,
                                    fontSize: current ? 26 : 21,
                                    shadows: [
                                      Shadow(
                                        offset: const Offset(0, 1),
                                        color: playable && !current
                                            ? Colors.white54
                                            : Colors.black45,
                                      ),
                                    ],
                                    height: 1.05,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (completed)
              Positioned(
                left: center - (starSize * 3 + 6) / 2,
                top: (constraints.maxHeight + height) / 2 - 19,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var s = 0; s < 3; s++) ...[
                        if (s > 0) const SizedBox(width: 2.5),
                        RatingStar(
                          earned: s < stars!,
                          size: starSize,
                          highContrast: highContrast,
                          palette: palette,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _IsoPlatformPainter extends CustomPainter {
  const _IsoPlatformPainter({
    required this.topColor,
    required this.bottomColor,
    required this.skirtColor,
    required this.borderColor,
    required this.elevated,
    this.accentGlow,
  });

  final Color topColor;
  final Color bottomColor;
  final Color skirtColor;
  final Color borderColor;
  final Color? accentGlow;
  final bool elevated;

  @override
  void paint(Canvas canvas, Size size) {
    const skirtDepth = 5.5;
    final faceRect = Rect.fromLTWH(0, 0, size.width, size.height - skirtDepth);
    final faceRRect = RRect.fromRectAndRadius(
      faceRect,
      const Radius.circular(13),
    );
    final skirtRRect = RRect.fromRectAndRadius(
      faceRect.translate(0, skirtDepth),
      const Radius.circular(13),
    );

    // Soft ground shadow.
    canvas.drawRRect(
      skirtRRect.inflate(1.2).shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: elevated ? .36 : .24),
    );

    if (accentGlow != null) {
      canvas.drawRRect(
        faceRRect.inflate(2.5),
        Paint()
          ..color = accentGlow!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
    }

    // 2.5D extruded underside skirt.
    canvas.drawRRect(skirtRRect, Paint()..color = skirtColor);

    // Top platform face with subtle directional lighting.
    canvas.drawRRect(
      faceRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topColor, bottomColor],
        ).createShader(faceRect),
    );

    // Crisp rim border.
    canvas.drawRRect(
      faceRRect.deflate(.6),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = elevated ? 2.0 : 1.3,
    );
  }

  @override
  bool shouldRepaint(_IsoPlatformPainter old) =>
      old.topColor != topColor ||
      old.bottomColor != bottomColor ||
      old.skirtColor != skirtColor ||
      old.borderColor != borderColor ||
      old.accentGlow != accentGlow ||
      old.elevated != elevated;
}

class _ChapterHeaderStop extends StatelessWidget {
  const _ChapterHeaderStop({required this.chapter, required this.palette});

  final int chapter;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.cardEdge, width: 1.4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .28),
              blurRadius: 0,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/art/journey/prop_signpost.webp',
                width: 28,
                height: 28,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    PathIcon(PathGlyph.sign, size: 22, color: palette.ink),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chapter ${chapter + 1} · ${chapterName(chapter)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        height: 1.15,
                      ),
                    ),
                    Text(
                      'Levels ${chapter * chapterSize + 1}–${chapterEnd(chapter)} · ${context.read<AppModel>().chapterClears(chapter)} / $chapterSize cleared',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.mutedInk,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ChestStop extends StatelessWidget {
  const _ChestStop(this.chapter, this.palette);
  final int chapter;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final model = context.read<AppModel>();
    final claimed = model.chapterClaimed(chapter);
    final ready = model.chapterReady(chapter);
    final clears = model.chapterClears(chapter);
    final status = claimed
        ? 'Treasure claimed'
        : ready
        ? 'Treasure ready · tap to open'
        : 'Locked · $clears / $chapterSize cleared';

    void onTap() {
      if (ready) {
        showChapterReward(context, chapter);
      } else {
        showGameDialog<void>(
          context,
          builder: (dialogContext) => GameDialog(
            title: '${chapterName(chapter)} treasure',
            art: SemanticAssetImage(
              claimed
                  ? SemanticAsset.treasureOpen
                  : SemanticAsset.treasureClosed,
              size: 56,
            ),
            body: claimed
                ? 'You already claimed ${chapterRewardCoins(chapter)} coins and $chapterRewardHints hint from this chapter.'
                : 'Complete all $chapterSize puzzles in Chapter ${chapter + 1} ($clears / $chapterSize) to unlock ${chapterRewardCoins(chapter)} coins and $chapterRewardHints hint.',
            actions: [
              ActionPill(
                label: 'OK',
                tone: ActionTone.primary,
                onTap: () => Navigator.pop(dialogContext),
              ),
            ],
          ),
        );
      }
    }

    return Center(
      child: Semantics(
        button: true,
        label: '${chapterName(chapter)}, $status',
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .32),
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: palette.surface.withValues(alpha: .96),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: ready ? palette.route : palette.cardEdge,
                width: ready ? 2.2 : 1.4,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 5, 14, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 48,
                      height: 46,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            bottom: 0,
                            child: Image.asset(
                              'assets/art/journey/iso_pedestal.png',
                              width: 46,
                              height: 36,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            child: SemanticAssetImage(
                              claimed
                                  ? SemanticAsset.treasureOpen
                                  : SemanticAsset.treasureClosed,
                              size: 30,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ready ? palette.route : palette.ink,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              height: 1.15,
                            ),
                          ),
                          Text(
                            '${chapterRewardCoins(chapter)} coins · $chapterRewardHints hint',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.mutedInk,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (ready) ...[
                      const SizedBox(width: 4),
                      PathIcon(
                        PathGlyph.chevron,
                        color: palette.route,
                        size: 20,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showChapterTreasures(BuildContext context) async {
  final pending = context.read<AppModel>().pendingChapterChests;
  if (pending.isEmpty) return;
  if (pending.length == 1) {
    await showChapterReward(context, pending.single);
    return;
  }
  final chapter = await showGameSheet<int>(
    context,
    builder: (context) {
      final model = context.watch<AppModel>();
      final palette = BoardPalette.palettes[model.theme]!;
      final pending = model.pendingChapterChests;
      return SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          itemCount: pending.length + 1,
          itemBuilder: (context, index) => index == 0
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Chapter treasures',
                      style: GameText.title(palette),
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GameCard(
                    onTap: () => Navigator.pop(context, pending[index - 1]),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        SemanticAssetImage(
                          SemanticAsset.treasureClosed,
                          size: 38,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            chapterName(pending[index - 1]),
                            style: GameText.heading(palette),
                          ),
                        ),
                        const PathIcon(PathGlyph.chevron),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
  if (chapter != null && context.mounted) {
    await showChapterReward(context, chapter);
  }
}
