import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../model/app_themes.dart';
import '../../ui/game_ui.dart';

/// A compact illustrated lesson header with one live, actionable next step.
class TutorialGuideCard extends StatelessWidget {
  const TutorialGuideCard({
    required this.title,
    required this.explanation,
    required this.instruction,
    required this.palette,
    required this.illustration,
    super.key,
  });

  final String title;
  final String explanation;
  final String instruction;
  final BoardPalette palette;
  final Widget illustration;

  @override
  Widget build(BuildContext context) {
    final instructionStyle = GameText.label(palette);
    final scaledFontSize = MediaQuery.textScalerOf(context)
        .scale(instructionStyle.fontSize ?? 14);
    // Reserve the same three lines throughout practice, so changing guidance
    // never shifts the board while a pointer is down.
    final instructionHeight = math.max(48.0, scaledFontSize * 1.5 * 3 + 16);
    return GameCard(
      padding: const EdgeInsets.all(GameTokens.spaceMd),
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
                  borderRadius: BorderRadius.circular(GameTokens.cardRadius),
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
                Icon(Icons.touch_app_rounded, color: palette.route, size: 20),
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
