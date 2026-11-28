import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/logic/puzzle_profile.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/views/components/puzzle_board.dart';

import '../support/boards.dart';

/// Renders representative generated boards with the real board painter, once
/// unsolved and once with the certified route drawn, so walls, ice, gates and
/// portals can be judged by eye. It runs only when `PATHWISE_CAPTURE_DIR` is
/// set; the sheets are inspection output and are never committed.
final _captureDir = Platform.environment['PATHWISE_CAPTURE_DIR'];

class _Static implements BoardControls {
  _Static(this.puzzle, this.path);

  final Puzzle puzzle;
  @override
  final List<int> path;

  @override
  int get tip => path.last;
  @override
  int? get hintCell => null;
  @override
  int get nextCheckpoint =>
      1 + path.where((cell) => puzzle.numbers[cell] != 0).length;
  @override
  bool get complete => path.length == puzzle.area;
  @override
  bool begin(int cell) => false;
  @override
  bool canStep(int cell) => false;
  @override
  void step(int cell) {}
  @override
  void end() {}
  @override
  void tap(int cell) {}
}

PuzzleSpec _spec(
  String id,
  int size,
  DifficultyBand band,
  Archetype archetype, {
  bool walls = false,
  bool ice = false,
  bool gate = false,
  bool portal = false,
}) => PuzzleSpec(
  id: 'sheet/$id',
  kind: GenerationKind.campaign,
  size: size,
  band: band,
  archetype: archetype,
  walls: walls,
  ice: ice,
  gate: gate,
  portal: portal,
);

Widget _cell(VerifiedPuzzle board, String label, bool solved) {
  final palette = BoardPalette.palettes[PathwiseTheme.field]!;
  final puzzle = board.puzzle;
  return SizedBox(
    width: 340,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xff222222)),
        ),
        const SizedBox(height: 4),
        SizedBox.square(
          dimension: 330,
          child: PuzzleBoard(
            model: _Static(puzzle, solved ? board.solution : [puzzle.start]),
            puzzle: puzzle,
            palette: palette,
          ),
        ),
      ],
    ),
  );
}

String _label(String name, VerifiedPuzzle board) {
  final p = board.profile!;
  return '$name  ${board.puzzle.size}×${board.puzzle.size}  ${p.band.name} '
      'D${p.difficulty.round()}  ${p.archetype.name}  clues ${board.puzzle.checkpoints.length}  '
      'steps ${p.deductionSteps}  traps ${p.trapCount}/${p.trapDepth}';
}

Future<void> _sheet(
  WidgetTester tester,
  String name,
  List<(String, VerifiedPuzzle)> boards, {
  required bool solved,
}) async {
  final key = GlobalKey();
  await tester.binding.setSurfaceSize(const Size(1440, 1900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xfff4f1ea),
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xfff4f1ea),
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 12,
                runSpacing: 14,
                children: [
                  for (final (title, board) in boards)
                    _cell(board, _label(title, board), solved),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_captureDir!).create(recursive: true);
    await File('$_captureDir/${solved ? 'solved' : 'puzzle'}-$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets(
    'writes contact sheets of generated boards',
    (tester) async {
      final sheets = <String, List<(String, VerifiedPuzzle)>>{
        'bands': [
          for (final (band, size) in const [
            (DifficultyBand.beginner, 4),
            (DifficultyBand.easy, 5),
            (DifficultyBand.intermediate, 5),
            (DifficultyBand.intermediate, 6),
            (DifficultyBand.advanced, 6),
            (DifficultyBand.advanced, 7),
            (DifficultyBand.expert, 7),
            (DifficultyBand.master, 7),
          ])
            for (var i = 0; i < 2; i++)
              (
                '${band.name}$size#$i',
                boardFor(
                  _spec(
                    'band-${band.name}-$size-$i',
                    size,
                    band,
                    Archetype.openOrder,
                  ),
                ),
              ),
        ],
        'walls': [
          for (final (archetype, size, band) in const [
            (Archetype.corridors, 6, DifficultyBand.intermediate),
            (Archetype.chambers, 6, DifficultyBand.intermediate),
            (Archetype.bottleneck, 6, DifficultyBand.advanced),
            (Archetype.interlock, 7, DifficultyBand.advanced),
            (Archetype.corridors, 7, DifficultyBand.advanced),
            (Archetype.chambers, 7, DifficultyBand.advanced),
          ])
            for (var i = 0; i < 3; i++)
              (
                '${archetype.name}$size#$i',
                boardFor(
                  _spec(
                    'walls-${archetype.name}-$size-$i',
                    size,
                    band,
                    archetype,
                    walls: true,
                  ),
                ),
              ),
        ],
        'mechanics': [
          for (var i = 0; i < 4; i++) ...[
            (
              'ice#$i',
              boardFor(
                _spec(
                  'ice-$i',
                  6,
                  DifficultyBand.advanced,
                  Archetype.directional,
                  ice: true,
                ),
              ),
            ),
            (
              'gate#$i',
              boardFor(
                _spec(
                  'gate-$i',
                  6,
                  DifficultyBand.advanced,
                  Archetype.keyed,
                  gate: true,
                ),
              ),
            ),
            (
              'portal#$i',
              boardFor(
                _spec(
                  'portal-$i',
                  6,
                  DifficultyBand.advanced,
                  Archetype.wormhole,
                  portal: true,
                ),
              ),
            ),
            (
              'split#$i',
              boardFor(
                _spec(
                  'split-$i',
                  6,
                  DifficultyBand.advanced,
                  Archetype.wormhole,
                  walls: true,
                  portal: true,
                ),
              ),
            ),
          ],
        ],
        'campaign': [
          for (final level in const [
            1,
            8,
            21,
            40,
            61,
            101,
            141,
            200,
            320,
            500,
            1000,
            10000,
            100000,
            1000000,
          ])
            ('level $level', levelBoard(level)),
        ],
        'modes': [
          for (final day in const ['2026-11-24', '2026-11-27', '2026-11-30'])
            for (final checkpoint in const [2, null])
              (
                'daily $day/${checkpoint ?? 'main'}',
                boardFor(dailySpec(day, checkpoint)),
              ),
          for (var i = 2; i < 12; i += 3)
            ('attack $i', boardFor(attackSpec('sheet/$i', i))),
        ],
      };
      for (final entry in sheets.entries) {
        await _sheet(tester, entry.key, entry.value, solved: false);
        await _sheet(tester, entry.key, entry.value, solved: true);
      }
    },
    skip: _captureDir == null,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
