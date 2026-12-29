import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../model/app_themes.dart';
import '../../ui/game_ui.dart';
import '../../ui/path_icon.dart';

/// A compact illustrated lesson header with one live, actionable next step.
class TutorialGuideCard extends StatelessWidget {
  const TutorialGuideCard({
    required this.title,
    required this.explanation,
    required this.instruction,
    required this.palette,
    required this.illustration,
    this.cueIcon,
    super.key,
  });

  final String title;
  final String explanation;
  final String instruction;
  final BoardPalette palette;
  final Widget illustration;
  final PathGlyph? cueIcon;

  @override
  Widget build(BuildContext context) {
    final instructionStyle = GameText.label(palette);
    final scaledFontSize = MediaQuery.textScalerOf(context)
        .scale(instructionStyle.fontSize ?? 14);
    if (cueIcon case final icon?) {
      return Column(
        children: [
          illustration,
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: GameText.display(palette),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            explanation,
            textAlign: TextAlign.center,
            style: GameText.body(palette),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              // Keep the board still as the instruction changes mid-drag.
              final lines =
                  (48 *
                          scaledFontSize /
                          (box.maxWidth - 64).clamp(1.0, double.infinity))
                      .ceil()
                      .clamp(2, 6);
              return Container(
                constraints: BoxConstraints(
                  minHeight: scaledFontSize * 1.14 * lines + 14,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: palette.route,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PathIcon(icon, color: palette.onRoute, size: 22),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          instruction,
                          style: instructionStyle.copyWith(
                            color: palette.onRoute,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );
    }
    // Reserve the same three lines throughout practice, so changing guidance
    // never shifts the board while a pointer is down.
    final instructionHeight = math.max(48.0, scaledFontSize * 1.5 * 3 + 16);
    return GameCard(
      padding: const EdgeInsets.all(
        GameTokens.cardRadius - GameTokens.smallRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [palette.surface, palette.quiet],
                  ),
                  border: Border.all(color: palette.cardEdge),
                  borderRadius: BorderRadius.circular(GameTokens.smallRadius),
                ),
                child: illustration,
              ),
              const SizedBox(width: GameTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: GameText.title(palette)),
                    ),
                    const SizedBox(height: GameTokens.space2xs),
                    Text(explanation, style: GameText.body(palette)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: GameTokens.spaceSm),
          Container(
            height: instructionHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: GameTokens.spaceSm,
              vertical: GameTokens.spaceXs,
            ),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [palette.surface, palette.quiet],
              ),
              border: Border.all(color: palette.cardEdge),
              borderRadius: BorderRadius.circular(GameTokens.smallRadius),
            ),
            child: Row(
              children: [
                PathIcon(PathGlyph.touch, color: palette.route, size: 20),
                const SizedBox(width: GameTokens.spaceXs),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      instruction,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: instructionStyle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
