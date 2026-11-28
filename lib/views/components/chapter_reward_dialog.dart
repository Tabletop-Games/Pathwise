import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../model/app_model.dart';
import '../../model/app_themes.dart';
import '../../model/journey.dart';
import '../../ui/game_art.dart';
import '../../ui/game_ui.dart';

Future<void> showChapterReward(BuildContext context, int chapter) =>
    showDialog<void>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => _ChapterRewardDialog(chapter: chapter),
    );

class _ChapterRewardDialog extends StatefulWidget {
  const _ChapterRewardDialog({required this.chapter});
  final int chapter;

  @override
  State<_ChapterRewardDialog> createState() => _ChapterRewardDialogState();
}

class _ChapterRewardDialogState extends State<_ChapterRewardDialog> {
  bool _opened = false;
  bool _claiming = false;
  bool _claimed = false;

  Future<void> _claim() async {
    if (_claiming || _claimed) return;
    final model = context.read<AppModel>();
    setState(() {
      _claiming = true;
      _opened = true;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(const Duration(milliseconds: 280));
    }
    final claimed = await model.claimChapter(widget.chapter);
    if (!mounted) return;
    setState(() {
      _claiming = false;
      _claimed = claimed;
      if (!claimed) _opened = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final ready = model.chapterReady(widget.chapter) && !model.storageError;

    return GameDialog(
      art: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              (_claimed ? palette.accent : palette.route).withValues(
                alpha: _claimed ? .34 : .26,
              ),
              Colors.transparent,
            ],
          ),
        ),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          child: GameArt(
            _opened ? ArtKind.treasureOpen : ArtKind.treasure,
            key: ValueKey(_opened),
            size: 74,
          ),
        ),
      ),
      title: chapterName(widget.chapter),
      body: _claimed
          ? 'Chapter ${widget.chapter + 1} treasure claimed!'
          : 'Chapter ${widget.chapter + 1} treasure',
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          _RewardChip(
            palette: palette,
            art: ArtKind.coin,
            label: '$chapterRewardCoins coins',
          ),
          _RewardChip(
            palette: palette,
            art: ArtKind.hint,
            label: '$chapterRewardHints hint',
          ),
        ],
      ),
      actions: [
        if (_claimed)
          ActionPill(
            label: 'Done',
            tone: ActionTone.primary,
            onTap: () => Navigator.pop(context),
          )
        else
          ActionPill(
            label: _claiming ? 'Opening...' : 'Claim treasure',
            tone: ActionTone.primary,
            onTap: ready && !_claiming ? _claim : null,
          ),
      ],
    );
  }
}

class _RewardChip extends StatelessWidget {
  const _RewardChip({
    required this.palette,
    required this.art,
    required this.label,
  });

  final BoardPalette palette;
  final ArtKind art;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: palette.quiet,
      borderRadius: BorderRadius.circular(GameTokens.pillRadius),
      border: Border.all(color: palette.cardEdge),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameArt(art, size: 18),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: palette.ink,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );
}
