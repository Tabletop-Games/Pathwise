import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/game_state.dart';
import '../model/journey.dart';
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import 'components/chapter_reward_dialog.dart';
import 'main_menu_view.dart';

part 'journey_landscape.dart';

/// A reverse, lazy route. Even distant level jumps require one offset
/// calculation and build only the rows around the destination.
class CampaignJourneyView extends StatefulWidget {
  const CampaignJourneyView({super.key});

  @override
  State<CampaignJourneyView> createState() => _CampaignJourneyViewState();
}

class _CampaignJourneyViewState extends State<CampaignJourneyView> {
  static const _slotsPerChapter = chapterSize + 2;

  ScrollController? _scroll;
  int? _lastFocusedLevel;
  int? _prefetchedChapter;
  double _extent = 72;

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
    final viewportHeight = scroll.position.viewportDimension;
    final target = _focusedOffset(
      _slotForLevel(math.min(level, _maxLevelForExtent(_extent))),
      viewportHeight,
    );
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
    final chapter = (scroll.offset / _extent / _slotsPerChapter).floor();
    _warmScenery(math.max(0, chapter));
  }

  void _warmScenery(int chapter) {
    if (_prefetchedChapter == chapter) return;
    _prefetchedChapter = chapter;
    unawaited(GameAssetCache.instance.preloadJourneyChapter(chapter));
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Future<void> _chooseChapter() async {
    final model = context.read<AppModel>();
    final maximumLevel = _maxLevelForExtent(_extent);
    final reached = chapterFor(math.min(model.highestUnlocked, maximumLevel));
    final chapter = await showGameSheet<int>(
      context,
      isScrollControlled: true,
      builder: (_) => _ChapterSelectorSheet(
        reachedChapter: reached,
        maximumChapter: chapterFor(maximumLevel),
      ),
    );
    if (mounted && chapter != null) _focusLevel(chapter * chapterSize + 1);
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final highContrast =
        model.theme == PathwiseTheme.signal ||
        MediaQuery.highContrastOf(context);
    final highest = model.highestUnlocked;
    final treasureCount = model.pendingChapterChests.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journey'),
        actions: [
          IconButton(
            tooltip: 'Recenter on current level',
            icon: const Icon(Icons.my_location),
            onPressed: () => _focusLevel(model.highestUnlocked),
          ),
          IconButton(
            tooltip: 'Chapters',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: _chooseChapter,
          ),
          IconButton(
            tooltip: 'Jump to level number',
            icon: const Icon(Icons.tag_rounded),
            onPressed: () async {
              final level = await showGameDialog<int>(
                context,
                builder: (_) =>
                    _JumpDialog(maximumLevel: _maxLevelForExtent(_extent)),
              );
              if (mounted && level != null) _focusLevel(level);
            },
          ),
        ],
      ),
      body: Material(
        color: palette.canvas,
        child: SafeArea(
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 550),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GameTokens.margin,
                    GameTokens.space2xs,
                    GameTokens.margin,
                    GameTokens.spaceXs,
                  ),
                  child: GameProgressBar(
                    value:
                        model.chapterClears(chapterFor(highest)) / chapterSize,
                    label:
                        'Chapter ${chapterFor(highest) + 1} · ${chapterName(chapterFor(highest))}',
                    valueLabel:
                        'Level $highest · ${model.chapterClears(chapterFor(highest))} / $chapterSize',
                  ),
                ),
              ),
              if (treasureCount > 0)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 550),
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
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 550),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final oldExtent = _extent;
                        final scaler = MediaQuery.textScalerOf(context);
                        _extent = 72 + math.max(0.0, scaler.scale(16) - 16) * 3;
                        final refocus =
                            _lastFocusedLevel != null &&
                            _lastFocusedLevel != highest;
                        _lastFocusedLevel = highest;
                        final previousOffset = _scroll?.hasClients == true
                            ? _scroll!.offset
                            : null;
                        _scroll ??= ScrollController(
                          initialScrollOffset: _focusedOffset(
                            _slotForLevel(
                              math.min(highest, _maxLevelForExtent(_extent)),
                            ),
                            constraints.maxHeight,
                          ),
                        )..addListener(_prefetchScenery);
                        if (refocus ||
                            (previousOffset != null && oldExtent != _extent)) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted) return;
                            if (refocus) {
                              _focusLevel(highest);
                            } else if (_scroll!.hasClients) {
                              _scroll!.jumpTo(
                                previousOffset! * _extent / oldExtent,
                              );
                            }
                          });
                        }
                        return Stack(
                          children: [
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _JourneyWorldPainter(
                                    scroll: _scroll!,
                                    extent: _extent,
                                    palette: palette,
                                    highContrast: highContrast,
                                    highestUnlocked: highest,
                                  ),
                                ),
                              ),
                            ),
                            ListView.builder(
                              padding: EdgeInsets.zero,
                              reverse: true,
                              itemExtent: _extent,
                              controller: _scroll,
                              itemBuilder: (context, index) => _buildStop(
                                context,
                                model,
                                palette,
                                highContrast,
                                index,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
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

class _ChapterSelectorSheet extends StatefulWidget {
  const _ChapterSelectorSheet({
    required this.reachedChapter,
    required this.maximumChapter,
  });

  final int reachedChapter, maximumChapter;

  @override
  State<_ChapterSelectorSheet> createState() => _ChapterSelectorSheetState();
}

class _ChapterSelectorSheetState extends State<_ChapterSelectorSheet> {
  final _chapterController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _chapterController.dispose();
    super.dispose();
  }

  void _jumpToChapter() {
    final number = int.tryParse(_chapterController.text.trim());
    if (number == null || number < 1 || number > widget.reachedChapter + 1) {
      setState(() {
        _error = 'Enter a chapter from 1 to ${widget.reachedChapter + 1}';
      });
      return;
    }
    Navigator.pop(context, number - 1);
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final current = widget.reachedChapter;
    final first = math.max(0, current - 5);
    // Keep the visible window fixed in size at any campaign depth. Older
    // chapters remain reachable through the indexed chapter field.
    final chapters = [
      current,
      if (current < widget.maximumChapter) current + 1,
      for (var c = current - 1; c >= first; c--) c,
    ];
    final currentClears = model.chapterClears(current);

    return FractionallySizedBox(
      heightFactor: .86,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          children: [
            const SizedBox(height: 4),
            Text('Choose a chapter', style: GameText.title(palette)),
            const SizedBox(height: 4),
            Text(
              'Chapter ${current + 1} · $currentClears of $chapterSize cleared',
              style: GameText.caption(palette),
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GameNumberField(
                  key: const ValueKey('journey-chapter-number'),
                  controller: _chapterController,
                  label: 'Chapter number',
                  hint: '1–${current + 1}',
                  error: _error,
                  onSubmitted: (_) => _jumpToChapter(),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: ActionPill(
                    label: 'Open chapter',
                    icon: Icons.arrow_forward_rounded,
                    tone: ActionTone.primary,
                    onTap: _jumpToChapter,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...chapters.map((chapter) {
              final start = chapter * chapterSize + 1;
              final available = model.canPlayLevel(start);
              final selected = chapter == current;
              final clears = model.chapterClears(chapter);
              final label =
                  'Chapter ${chapter + 1}, ${chapterName(chapter)}, levels $start to ${chapterEnd(chapter)}, $clears of $chapterSize cleared, ${selected
                      ? 'current chapter'
                      : available
                      ? 'available'
                      : 'locked'}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  key: ValueKey('journey-chapter-choice-$chapter'),
                  button: available,
                  enabled: available,
                  selected: selected,
                  label: label,
                  onTap: available
                      ? () => Navigator.pop(context, chapter)
                      : null,
                  child: ExcludeSemantics(
                    child: GameCard(
                      selected: selected,
                      onTap: available
                          ? () => Navigator.pop(context, chapter)
                          : null,
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset(
                              biomeAssetPath(biomeForChapter(chapter)),
                              width: 58,
                              height: 58,
                              fit: BoxFit.cover,
                              cacheWidth: 120,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${chapter + 1} · ${chapterName(chapter)}',
                                  style: GameText.heading(palette),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Levels $start–${chapterEnd(chapter)}',
                                  style: GameText.caption(palette),
                                ),
                                const SizedBox(height: 5),
                                GameProgressBar(
                                  value: clears / chapterSize,
                                  label: selected
                                      ? 'Current chapter · $clears / $chapterSize'
                                      : '$clears / $chapterSize cleared',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            selected
                                ? Icons.my_location_rounded
                                : available
                                ? Icons.chevron_right_rounded
                                : Icons.lock_outline_rounded,
                            color: selected ? palette.route : palette.mutedInk,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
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
      current ? 78.0 : 70.0,
      math.min(130.0, textScale * (level.toString().length * .56 + 1.45)),
    );
    final height = math.max(current ? 66.0 : 58.0, textScale + 26);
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
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (!playable)
                                Icon(
                                  Icons.lock_outline_rounded,
                                  color: numberInk,
                                  size: 12,
                                ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$level',
                                    maxLines: 1,
                                    style: GameText.numeric(
                                      TextStyle(
                                        color: numberInk,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 17,
                                        height: 1.05,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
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
                top: (constraints.maxHeight - height) / 2 - 5 + height - 4,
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
                    Icon(Icons.signpost_rounded, size: 22, color: palette.ink),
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
                ? 'You already claimed $chapterRewardCoins coins and $chapterRewardHints hint from this chapter.'
                : 'Complete all $chapterSize puzzles in Chapter ${chapter + 1} ($clears / $chapterSize) to unlock $chapterRewardCoins coins and $chapterRewardHints hint.',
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
                            '$chapterRewardCoins coins · $chapterRewardHints hint',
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
                      Icon(
                        Icons.chevron_right_rounded,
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
                        const Icon(Icons.chevron_right_rounded),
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

class _JumpDialog extends StatefulWidget {
  const _JumpDialog({required this.maximumLevel});

  final int maximumLevel;

  @override
  State<_JumpDialog> createState() => _JumpDialogState();
}

class _JumpDialogState extends State<_JumpDialog> {
  String _input = '';

  int? get _level => int.tryParse(_input.trim(), radix: 10);

  bool get _valid =>
      _level != null && _level! > 0 && _level! <= widget.maximumLevel;

  void _submit() {
    if (_valid) Navigator.pop(context, _level);
  }

  @override
  Widget build(BuildContext context) {
    return GameDialog(
      title: 'Jump to level',
      body:
          'Levels range from 1 through ${widget.maximumLevel}. Locked levels remain visible on the map.',
      child: GameNumberField(
        key: const ValueKey('journey-jump-level-input'),
        label: 'Level number',
        autofocus: true,
        onChanged: (value) => setState(() => _input = value),
        onSubmitted: (_) => _submit(),
        error: _input.isNotEmpty && !_valid
            ? 'Enter a level from 1 to ${widget.maximumLevel}'
            : null,
      ),
      actions: [
        ActionPill(
          label: 'Cancel',
          tone: ActionTone.quiet,
          onTap: () => Navigator.pop(context),
        ),
        ActionPill(
          label: 'Jump to level',
          icon: Icons.arrow_forward_rounded,
          tone: ActionTone.primary,
          onTap: _valid ? _submit : null,
        ),
      ],
    );
  }
}
