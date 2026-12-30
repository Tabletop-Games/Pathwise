import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/theme_mastery.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/ui/theme_scene.dart';
import 'package:pathwise/views/components/puzzle_board.dart';
import 'package:pathwise/views/puzzle_view.dart';
import 'package:pathwise/views/theme_mastery_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';
import '../support/material_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await loader.load();
    await loadMaterialFont();
  });
  testWidgets(
    'collectibles isolate the candidate finish from the equipped scene',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'archivedCoins': 300000},
      );
      addTearDown(model.dispose);
      const field = PathwiseTheme.field;
      for (final stage in [ThemeStage.living, ThemeStage.craft]) {
        expect(await model.applyThemeStage(field, stage), isTrue);
      }
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: model,
          child: const MaterialApp(
            home: ThemeScene(
              theme: field,
              stage: ThemeStage.craft,
              scenic: false,
              child: Row(
                children: [
                  SizedBox.square(dimension: 96, child: ThemeThumbnail(field)),
                  SizedBox.square(
                    dimension: 96,
                    child: ThemeThumbnail(PathwiseTheme.sakura),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final boards = find.byType(LevelOneBoardPreview);
      expect(boards, findsNWidgets(2));
      expect(ThemeScene.inlayOf(tester.element(boards.first)), isNotNull);
      expect(ThemeScene.inlayOf(tester.element(boards.last)), isNull);
      expect(await model.applyThemeStage(field, ThemeStage.original), isTrue);
      await tester.pump();
      expect(ThemeScene.inlayOf(tester.element(boards.first)), isNull);
      expect(model.themeRank(field), ThemeStage.craft);
    },
  );
  test(
    'Mastery is optional, ordered, discounted once and saved atomically',
    () async {
      final storage = MemoryStorage();
      final model = AppModel(
        storage: storage,
        snapshot: {'archivedCoins': 300000},
      );
      addTearDown(model.dispose);
      const theme = PathwiseTheme.field;
      final start = model.coinBalance;
      expect(
        await model.applyThemeStage(PathwiseTheme.sakura, ThemeStage.living),
        false,
      );
      expect(await model.applyThemeStage(theme, ThemeStage.dusk), false);
      storage.fail = true;
      expect(await model.applyThemeStage(theme, ThemeStage.living), false);
      expect(model.coinBalance, start);
      expect(model.themeRank(theme), ThemeStage.original);
      storage.fail = false;
      await model.flush();
      for (final stage in ThemeStage.values.skip(1)) {
        expect(model.themeStagePrice(stage), stage.price ~/ 10);
        expect(await model.applyThemeStage(theme, stage), true);
        expect(model.themeStagePrice(stage), stage.price);
      }
      expect(await model.applyThemeStage(theme, ThemeStage.original), true);
      expect(model.coinBalance, start - 2350);
      final restored = AppModel(
        storage: storage,
        snapshot: await storage.load(),
      );
      addTearDown(restored.dispose);
      expect(restored.themeStyle(theme), ThemeStage.original);
      expect(restored.themeRank(theme), ThemeStage.dusk);
      expect(await restored.applyThemeStage(theme, ThemeStage.dusk), true);
      expect(restored.coinBalance, start - 2350);
      expect(
        await restored.applyThemeStage(
          PathwiseTheme.blackwater,
          ThemeStage.living,
        ),
        true,
      );
      expect(restored.coinBalance, start - 2850);
    },
  );
  testWidgets(
    'Visual upgrades keep the live puzzle interactive and unchanged',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ads = AdService(),
          billing = BillingService(persist: (_) async => true);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'archivedCoins': 300000},
        loader: (_) async => fixture(),
      )..setHaptics(false);
      addTearDown(ads.dispose);
      addTearDown(billing.dispose);
      addTearDown(model.dispose);
      await model.open(const PuzzleId.level(1));
      final key = GlobalKey();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: model),
            ChangeNotifierProvider.value(value: ads),
            ChangeNotifierProvider.value(value: billing),
          ],
          child: MaterialApp(
            theme: BoardPalette.palettes[PathwiseTheme.field]!.theme,
            home: RepaintBoundary(key: key, child: const PuzzleView()),
          ),
        ),
      );
      final out = Platform.environment['MASTERY_PLAY'];
      for (final stage in ThemeStage.values) {
        if (stage != ThemeStage.original)
          expect(await model.applyThemeStage(PathwiseTheme.field, stage), true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          find.byType(ThemeScene),
          stage == ThemeStage.original ? findsNothing : findsOneWidget,
        );
        expect(model.path, [0]);
        if (out != null) {
          final element = key.currentContext!;
          await tester.runAsync(() async {
            await precacheImage(
              AssetImage(themeBackground(PathwiseTheme.field)),
              element,
            );
          });
          await tester.pump(const Duration(seconds: 2));
          await tester.runAsync(() async {
            final image =
                await (element.findRenderObject()! as RenderRepaintBoundary)
                    .toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('$out/${stage.index}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      final board = tester.getRect(find.byKey(const ValueKey('board-layer')));
      await tester.tapAt(
        board.topLeft + Offset(board.width / 2, board.height / 6),
      );
      await tester.pump();
      expect(model.path, [0, 1]);
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
    },
  );
  testWidgets(
    'All theme previews support reduced motion, narrow layouts and large text',
    (tester) async {
      expect(PathwiseTheme.values.map(themeBackground).toSet(), hasLength(27));
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'archivedCoins': 300000},
      );
      addTearDown(model.dispose);
      final out = Platform.environment['MASTERY_CAPTURE'];
      await tester.binding.setSurfaceSize(Size(out == null ? 320 : 390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final t in PathwiseTheme.values) {
        final key = GlobalKey();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: model,
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(out == null ? 320 : 390, 844),
                  disableAnimations: true,
                  textScaler: TextScaler.linear(out == null ? 1.6 : 1),
                ),
                child: RepaintBoundary(
                  key: key,
                  child: ThemeMasteryView(t, key: ValueKey(t)),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final target = find.byTooltip('Day and night');
        if (out == null) await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.text('Day and night'), findsOneWidget);
        if (out == null && t == PathwiseTheme.field) {
          final before = model.coinBalance;
          for (final label in [
            'Preview night',
            'View scenery',
            'Show board',
            'Preview day',
          ]) {
            final control = find.byTooltip(label);
            await tester.ensureVisible(control);
            await tester.tap(control);
            await tester.pumpAndSettle();
          }
          final next = find.text('View next upgrade');
          await tester.ensureVisible(next);
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(find.text('Living scenery'), findsOneWidget);
          expect(model.coinBalance, before);
          expect(model.themeRank(t), ThemeStage.original);
        }
        if (out != null) {
          final element = key.currentContext!;
          await tester.runAsync(() async {
            await precacheImage(AssetImage(themeBackground(t)), element);
          });
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final image =
                await (element.findRenderObject()! as RenderRepaintBoundary)
                    .toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('$out/${t.name}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
