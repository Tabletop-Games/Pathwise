import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/ui/game_ui.dart';
import 'package:pathwise/ui/path_icon.dart';

void main() {
  for (final side in [16, 20, 26])
    testWidgets(
      'control silhouettes remain distinct at $side dp on every palette',
      (tester) async {
        const icons = PathGlyph.values;
        final key = GlobalKey();
        await tester.binding.setSurfaceSize(
          Size(side * icons.length.toDouble(), side * 9.0),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final issues = <String>[];
        for (final entry in BoardPalette.palettes.entries) {
          final p = entry.value;
          final pairs = [
            (p.canvas, p.ink),
            (p.surface, p.route),
            (p.quiet, p.mutedInk),
            (p.cardTop, p.ink),
            (p.cardBottom, p.mutedInk),
            (p.route, p.onRoute),
            (p.buttonTop, p.onRoute),
            (p.buttonBottom, p.onRoute),
            (p.accent, p.onAccent),
          ];
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: RepaintBoundary(
                key: key,
                child: Column(
                  children: [
                    for (final (bg, ink) in pairs)
                      ColoredBox(
                        color: bg,
                        child: Row(
                          children: [
                            for (final icon in icons)
                              PathIcon(icon, size: side.toDouble(), color: ink),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          if (entry.key == BoardPalette.palettes.keys.first) {
            await tester.runAsync(
              () => Future.wait([
                for (final icon in icons)
                  if (icon.asset != null)
                    precacheImage(AssetImage(icon.asset!), key.currentContext!),
              ]),
            );
            await tester.pump();
          }
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final pixels = await tester.runAsync(() async {
            final img = await boundary.toImage();
            final bytes = await img.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            img.dispose();
            return bytes!;
          });
          // Count solid contrasting pixels, allowing anti-aliased edges and painted
          // highlights. This is a visibility regression check, not a text metric.
          for (final (row, (bg, _)) in pairs.indexed) {
            final base = bg.computeLuminance() + .05;
            for (final (col, icon) in icons.indexed) {
              int visible = 0;
              for (int y = 0; y < side; y++) {
                for (int x = 0; x < side; x++) {
                  final i =
                      4 *
                      ((row * side + y) * side * icons.length + col * side + x);
                  final lum =
                      Color.fromARGB(
                        255,
                        pixels!.getUint8(i),
                        pixels.getUint8(i + 1),
                        pixels.getUint8(i + 2),
                      ).computeLuminance() +
                      .05;
                  if (lum >= 3 * base || base >= 3 * lum) visible++;
                }
              }
              if (visible < side * side * .03)
                issues.add('${entry.key.name} row $row ${icon.name} $visible');
            }
          }
        }
        expect(issues, isEmpty);
      },
    );
}
