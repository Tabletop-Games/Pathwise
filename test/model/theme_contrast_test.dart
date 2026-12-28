import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/game_ui.dart';
import 'package:pathwise/views/journey_rewards.dart';

void main() {
  test('text, route and reward controls remain distinct across all themes', () {
    final issues = <String>[];
    for (final theme in PathwiseTheme.values) {
      final p = BoardPalette.palettes[theme]!;
      void check(
        String name,
        Color ink,
        Color background, [
        double minimum = 4.5,
      ]) {
        final a = ink.computeLuminance() + .05,
            b = background.computeLuminance() + .05;
        final ratio = a > b ? a / b : b / a;
        if (ratio < minimum)
          issues.add('${theme.name} $name: ${ratio.toStringAsFixed(2)}');
      }

      for (final entry in {
        'surface': p.surface,
        'canvas': p.canvas,
        'mid': p.canvasMid,
        'bottom': p.canvasBottom,
        'card': p.cardBottom,
        'card top': p.cardTop,
        'quiet': p.quiet,
        'track': p.track,
      }.entries) {
        check('ink on ${entry.key}', p.ink, entry.value);
        check('muted on ${entry.key}', p.mutedInk, entry.value);
        check('action on ${entry.key}', p.route, entry.value);
      }
      check('button top', p.onRoute, p.buttonTop);
      check('button bottom', p.onRoute, p.buttonBottom);
      check('route on tile', p.route, p.tile, 3);
      check('route on covered tile', p.route, p.covered, 3);
      for (final multiplier in [2, 3, 4]) {
        for (final selected in [true, false]) {
          final style = multiplierColors(p, multiplier, selected: selected);
          for (final bg in style.gradient) {
            check('$multiplier× selected=$selected', style.ink, bg);
            if (!selected)
              check(
                '$multiplier× moving',
                style.ink,
                Color.alphaBlend(style.tint, bg),
              );
          }
        }
      }
    }
    expect(issues, isEmpty);
  });

  test('every theme has its own color identity', () {
    final identities = <String, PathwiseTheme>{};
    for (final theme in PathwiseTheme.values) {
      final palette = BoardPalette.palettes[theme]!;
      final identity = [
        palette.canvas,
        palette.surface,
        palette.route,
        palette.accent,
      ].map((color) => color.toARGB32()).join(':');
      expect(
        identities.containsKey(identity),
        isFalse,
        reason:
            '${theme.label} shares all signature colors with '
            '${identities[identity]?.label}',
      );
      identities[identity] = theme;
    }
  });

  test('every catalogue palette provides readable card and action colours', () {
    for (final theme in PathwiseTheme.values) {
      final palette = BoardPalette.palettes[theme]!;
      final scheme = palette.theme.colorScheme;
      double contrast(Color a, Color b) {
        final x = a.computeLuminance();
        final y = b.computeLuminance();
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      expect(
        contrast(palette.ink, palette.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} surface',
      );
      expect(
        contrast(palette.ink, palette.cardBottom),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} cardBottom',
      );
      expect(
        contrast(scheme.primary, scheme.onPrimary),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} primary',
      );
      expect(
        contrast(palette.buttonTop, palette.onRoute),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} buttonTop',
      );
      expect(
        contrast(palette.accent, palette.onAccent),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} accent',
      );
      expect(
        contrast(scheme.secondary, scheme.onSecondary),
        greaterThanOrEqualTo(4.5),
        reason: '${theme.label} apply',
      );
      if (theme == PathwiseTheme.signal) {
        expect(
          contrast(palette.ink, palette.surface),
          greaterThanOrEqualTo(7.0),
          reason: 'High Contrast AAA ink/surface',
        );
      }
    }
  });

  test('theme foregrounds meet 4.5:1 against their paired surfaces', () {
    double contrast(Color first, Color second) {
      final a = first.computeLuminance();
      final b = second.computeLuminance();
      return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    }

    for (final theme in PathwiseTheme.values) {
      final palette = BoardPalette.palettes[theme]!;
      for (final (foreground, background) in [
        (palette.ink, palette.surface),
        (palette.muted, palette.canvas),
        (palette.onRoute, palette.route),
        (palette.onAccent, palette.accent),
      ]) {
        expect(
          contrast(foreground, background),
          greaterThanOrEqualTo(4.5),
          reason: theme.label,
        );
      }
    }
  });
}
