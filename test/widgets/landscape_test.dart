import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/ui/game_ui.dart';

void main() {
  testWidgets('landscapes follow the theme and respect contrast settings', (
    tester,
  ) async {
    for (final theme in PathwiseTheme.values) {
      for (final highContrast in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: BoardPalette.palettes[theme]!.theme,
            themeAnimationDuration: Duration.zero,
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                highContrast: highContrast,
              ),
              child: const AtmosphericBackdrop(
                scenic: true,
                child: SizedBox.expand(),
              ),
            ),
          ),
        );
        final art = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(AtmosphericBackdrop),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((w) => w.decoration)
            .whereType<BoxDecoration>()
            .map((d) => d.image?.image)
            .whereType<AssetImage>()
            .map((image) => image.assetName);
        final plain =
            highContrast ||
            theme == PathwiseTheme.amoledCarbon ||
            theme == PathwiseTheme.signal;
        expect(
          art,
          plain ? isEmpty : equals([vistaAssetPath(biomeForTheme(theme))]),
          reason: theme.name,
        );
      }
    }
  });
}
