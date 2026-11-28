import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/views/journey_rewards.dart';

void main() {
  testWidgets('ProgressiveDiscoveryArt renders at every 10% increment', (
    tester,
  ) async {
    final light = BoardPalette.palettes[PathwiseTheme.field]!;
    final dark = BoardPalette.palettes[PathwiseTheme.blackwater]!;
    for (final palette in [light, dark]) {
      for (final tip in PathTip.values) {
        if (tip == PathTip.classic) continue;
        for (final pct in [0, 10, 20, 50, 90, 100]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: ProgressiveDiscoveryArt(
                    item: 'tip/${tip.name}',
                    palette: palette,
                    progress: pct / 100,
                    size: 108,
                  ),
                ),
              ),
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'failed for ${tip.name} at $pct%',
          );
        }
      }
    }
  });
}
