import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/theme_mastery.dart';
import '../model/user_preferences.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import '../ui/theme_scene.dart';
import 'components/puzzle_board.dart';
import 'game_navigation.dart';

class ThemeMasteryView extends StatefulWidget {
  const ThemeMasteryView(this.theme, {this.preview = false, super.key});
  final bool preview;
  final PathwiseTheme theme;
  @override
  State<ThemeMasteryView> createState() => _MasteryState();
}

class _MasteryState extends State<ThemeMasteryView> {
  ThemeStage? selection;
  bool busy = false, night = false, landscape = false;
  Future<void> apply(AppModel model, ThemeStage stage) async {
    if (busy) return;
    setState(() {
      busy = true;
      selection = stage;
    });
    final ok = await model.applyThemeStage(widget.theme, stage);
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '${stage.title} applied to ${widget.theme.label}'
                : 'Couldn’t save this change. Please try again.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>(),
        t = widget.theme,
        p = BoardPalette.palettes[t]!;
    final rank = m.themeRank(t), active = m.themeStyle(t);
    final stage =
        selection ??
        (widget.preview || !m.ownsTheme(t) ? active : rank.next ?? active);
    final owned = stage.index <= rank.index;
    final cost = m.themeStagePrice(stage);
    final missing = cost - m.coinBalance;
    final description = switch (stage) {
      ThemeStage.original => 'This landscape comes with the theme. Switch back without losing upgrades.',
      ThemeStage.living =>
        'Soft light and a gently moving landscape behind your puzzle.',
      ThemeStage.craft =>
        'Polished tile faces with metal inlays around each edge.',
      ThemeStage.weather =>
        'Drifting weather behind the board, clear of your path.',
      ThemeStage.dusk =>
        'Warm daylight from 6 am and moonlight from 6 pm, in local time.',
    };
    return Theme(
      data: p.theme,
      child: Scaffold(
        bottomNavigationBar: const GameNavigation(tab: GameTab.store),
        backgroundColor: p.canvas,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                children: [
                  GamePageHeader(
                    title: 'Upgrade',
                    trailing: BalanceChip(coins: m.coinBalance),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(t.label, style: GameText.title(p)),
                            ),
                            IconButton(
                              tooltip: 'Upgrade details',
                              icon: PathIcon(PathGlyph.info, color: p.muted),
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (ctx) => Theme(
                                  data: p.theme,
                                  child: AlertDialog(
                                    backgroundColor: p.surface,
                                    title: Text(
                                      stage.title,
                                      style: GameText.title(p),
                                    ),
                                    scrollable: true,
                                    content: Text(
                                      [
                                        description,
                                        if (m.ownsTheme(t))
                                          'Using ${active.title} · ${rank.index} of ${ThemeStage.values.length - 1} upgrades unlocked.',
                                        if (!owned)
                                          'Unlock for ${formatCoins(cost)} coins.' +
                                              (cost < stage.price
                                                  ? ' Your first unlock is 90% off. Other themes cost ${formatCoins(stage.price)} coins each.'
                                                  : ''),
                                        'Each upgrade includes the previous effects. Switch back for free.',
                                        if (MediaQuery.highContrastOf(context)) 'High contrast turns off effects during play.',
                                        if (MediaQuery.disableAnimationsOf(
                                          context,
                                        ))
                                          'Reduced motion keeps scenery still.',
                                      ].join('\n\n'),
                                      style: GameText.body(p),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Done'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: AspectRatio(
                            aspectRatio: .96,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ThemeScene(
                                  theme: t,
                                  stage: stage,
                                  preview: true,
                                  night: night,
                                  child: Center(
                                    child: landscape
                                        ? null
                                        : FractionallySizedBox(
                                            widthFactor: .64,
                                            child: AspectRatio(
                                              aspectRatio: 1,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: p.surface,
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                child: Padding(
                                                  padding: const EdgeInsets.all(
                                                    8,
                                                  ),
                                                  child: LevelOneBoardPreview(
                                                    palette: p,
                                                    tip: m.equippedTip,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
                                ),

                                Positioned(
                                  left: 12,
                                  right: 12,
                                  bottom: 12,
                                  child: Row(
                                    children: [
                                      _control(
                                        p,
                                        landscape
                                            ? 'Show board'
                                            : 'View scenery',
                                        landscape
                                            ? PathGlyph.tiles
                                            : PathGlyph.scenery,
                                        () => setState(
                                          () => landscape = !landscape,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (stage == ThemeStage.dusk)
                                        _control(
                                          p,
                                          night
                                              ? 'Preview day'
                                              : 'Preview night',
                                          night
                                              ? PathGlyph.daylight
                                              : PathGlyph.moon,
                                          () => setState(() => night = !night),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, box) {
                            final unit = MediaQuery.textScalerOf(context)
                                .scale(12);
                            final columns = (box.maxWidth / (unit * 5.3))
                                .floor()
                                .clamp(1, 5);
                            return Wrap(
                              alignment: WrapAlignment.center,
                              runSpacing: 6,
                              children: [
                                for (final s in ThemeStage.values)
                                  SizedBox(
                                    width: box.maxWidth / columns,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: _option(p, s, stage == s),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 24),
                        Text(
                          stage.title,
                          textAlign: TextAlign.center,
                          style: GameText.title(p),
                        ),
                        const SizedBox(height: 12),
                        if (!m.ownsTheme(t))
                          GameButton(
                            label: stage == ThemeStage.original
                                ? 'Buy & equip'
                                : 'Buy base theme',
                            variant: GameButtonVariant.purchase,
                            price: economy.themePrice(t),
                            affordable: m.coinBalance >= economy.themePrice(t),
                            onPressed: busy
                                ? null
                                : () => Navigator.pop(context, true),
                          )
                        else if (owned)
                          GameButton(
                            label: active == stage
                                ? 'Applied'
                                : 'Apply for free',
                            onPressed: busy || active == stage
                                ? null
                                : () => apply(m, stage),
                          )
                        else if (rank.next != stage) ...[
                          Text(
                            'Unlock ${rank.next!.title} first.',
                            textAlign: TextAlign.center,
                            style: GameText.body(p),
                          ),
                          const SizedBox(height: 12),
                          GameButton(
                            label: 'View next upgrade',
                            onPressed: busy
                                ? null
                                : () => setState(() => selection = rank.next),
                          ),
                        ] else ...[
                          if (missing > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                'Need ${formatCoins(missing)} more coins',
                                textAlign: TextAlign.center,
                                style: GameText.caption(p),
                              ),
                            ),
                          GameButton(
                            label: 'Unlock',
                            variant: GameButtonVariant.purchase,
                            price: cost,
                            affordable: missing <= 0,
                            loading: busy,
                            onPressed: busy || missing > 0
                                ? null
                                : () => apply(m, stage),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _control(
    BoardPalette p,
    String label,
    PathGlyph glyph,
    VoidCallback tap,
  ) => Material(
    color: p.surface,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: label,
      icon: PathIcon(glyph, color: p.ink),
      onPressed: tap,
    ),
  );
  Widget _option(BoardPalette p, ThemeStage s, bool selected) {
    final (label, glyph) = switch (s) {
      ThemeStage.original => ('Base', PathGlyph.scenery),
      ThemeStage.living => ('Motion', PathGlyph.motion),
      ThemeStage.craft => ('Tiles', PathGlyph.tiles),
      ThemeStage.weather => ('Weather', PathGlyph.cloud),
      ThemeStage.dusk => ('Light', PathGlyph.daylight),
    };
    final color = selected ? p.onRoute : p.ink;
    return Semantics(
      selected: selected,
      button: true,
      child: Tooltip(
        message: s.title,
        child: Material(
          borderRadius: BorderRadius.circular(16),
          color: selected ? p.route : Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: busy ? null : () => setState(() => selection = s),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  PathIcon(glyph, color: color),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: GameText.caption(p)
                        .copyWith(color: color, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
