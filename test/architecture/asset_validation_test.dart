import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/ui/art/game_assets.dart';

/// Terrain strips and biome backdrops are intentionally opaque.
bool _opaqueByDesign(String path) =>
    path.startsWith('assets/art/biomes/') || path.endsWith('_terrain.webp');

List<File> _files(String dir) =>
    Directory(dir).listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

String _libSource() => [
  for (final file in _files('lib').where((f) => f.path.endsWith('.dart')))
    file.readAsStringSync(),
].join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Play listing uses one documented launcher icon and a feature graphic',
    () async {
      const listing = {
        'marketing/play/pathwise-launcher-icon-512.png': (512, 512),
        'marketing/play/pathwise-feature-graphic.png': (1024, 500),
      };
      final icons = _files('marketing/play')
          .map((file) => file.path)
          .where((path) => path.split('/').last.toLowerCase().contains('icon'));
      expect(icons, [listing.keys.first]);
      final manifest = jsonDecode(
        File('marketing/play/listing.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(manifest.keys, unorderedEquals(['launcher', 'feature']));
      expect(manifest['launcher'], listing.keys.first);
      expect(manifest['feature'], listing.keys.last);
      for (final entry in listing.entries) {
        expect(manifest.values, contains(entry.key));
        final descriptor = await ui.ImmutableBuffer.fromUint8List(
          File(entry.key).readAsBytesSync(),
        );
        try {
          final image = await ui.ImageDescriptor.encoded(descriptor);
          try {
            expect((image.width, image.height), entry.value, reason: entry.key);
          } finally {
            image.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      }
    },
  );

  test(
    'checkpoint medallions stay centered when the route changes state',
    () async {
      for (final asset in [
        SemanticAsset.boardIvory,
        SemanticAsset.boardGold,
        SemanticAsset.boardJade,
      ]) {
        final codec = await ui.instantiateImageCodec(
          await File(asset.path).readAsBytes(),
        );
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          // Check the visible rim, ignoring translucent fringe and shadows.
          for (final horizontal in [true, false]) {
            final length = horizontal ? image.width : image.height;
            final middle = (horizontal ? image.height : image.width) ~/ 2;
            final opaque = List.generate(length, (i) => i).where((i) {
              final pixel = horizontal
                  ? middle * image.width + i
                  : i * image.width + middle;
              return bytes.getUint8(pixel * 4 + 3) >= 180;
            });
            expect(opaque.first, greaterThan(4), reason: asset.path);
            expect(opaque.last, lessThan(length - 5), reason: asset.path);
            expect(
              (opaque.first + opaque.last) / 2,
              closeTo((length - 1) / 2, 1.5),
              reason: asset.path,
            );
          }
        } finally {
          image.dispose();
        }
      }
    },
  );

  test('every tip has artwork and the tips folder holds nothing else', () {
    final expected = {for (final tip in PathTip.values) tipAssetPath(tip)};
    final found = {
      for (final file in _files('assets/art/tips'))
        file.path.replaceAll('\\', '/'),
    };
    expect(found, expected);
  });

  test('every semantic artwork entry has its own bundled illustration', () {
    final source = _libSource();
    final paths = <String>{};
    final missing = <String>[];
    final duplicates = <String>[];
    for (final asset in SemanticAsset.values) {
      expect(
        source,
        matches(RegExp('SemanticAsset\\.${asset.name}\\b')),
        reason: 'unused semantic illustration: ${asset.name}',
      );
      expect(asset.path, startsWith('assets/art/'));
      if (!File(asset.path).existsSync())
        missing.add('${asset.name}: ${asset.path}');
      if (!paths.add(asset.path))
        duplicates.add('${asset.name}: ${asset.path}');
    }
    expect(missing, isEmpty, reason: 'missing semantic art: $missing');
    expect(duplicates, isEmpty, reason: 'shared semantic art: $duplicates');
  });

  test('every bundled asset folder is declared in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final folder in [
      'art/tips',
      'art/resources',
      'art/ui',
      'art/biomes',
    ]) {
      expect(pubspec, contains('assets/$folder/'), reason: folder);
    }
    expect(pubspec, contains('assets/art/journey/'));
    expect(pubspec, contains('assets/audio/'));
    expect(pubspec, contains('assets/data/fortune-prizes.json'));
  });

  test('no bundled artwork or sound is orphaned', () {
    final source = _libSource();
    final orphans = [
      for (final dir in ['assets/art', 'assets/audio'])
        for (final file in _files(dir))
          if (!file.path.startsWith('assets/art/tips/') &&
              !source.contains(file.path.replaceAll('\\', '/')))
            file.path,
    ];
    expect(orphans, isEmpty, reason: 'unreferenced assets: $orphans');
  });

  test('no two bundled assets are byte-identical', () {
    final seen = <String, String>{};
    for (final file in [..._files('assets/art'), ..._files('assets/audio')]) {
      final digest = sha256.convert(file.readAsBytesSync()).toString();
      expect(
        seen[digest],
        isNull,
        reason: '${file.path} duplicates ${seen[digest]}',
      );
      seen[digest] = file.path;
    }
  });

  test(
    'transparent artwork has no residual alpha in its outer 2px border',
    () async {
      final files = [
        for (final file in _files('assets/art'))
          if ((file.path.endsWith('.webp') || file.path.endsWith('.png')) &&
              !_opaqueByDesign(file.path.replaceAll('\\', '/')))
            file,
      ];
      expect(files.length, greaterThan(50));
      for (final file in files) {
        final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final width = image.width;
        final height = image.height;
        var visiblePixels = 0;
        int? firstRow;
        var lastRow = 0;
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final border = x < 2 || x >= width - 2 || y < 2 || y >= height - 2;
            final alpha = data.getUint8((y * width + x) * 4 + 3);
            if (alpha >= 128) {
              firstRow ??= y;
              lastRow = y;
              visiblePixels++;
            }
            if (!border) continue;
            expect(
              alpha,
              0,
              reason: '${file.path} has residual alpha $alpha at ($x, $y)',
            );
          }
        }
        expect(visiblePixels, greaterThan(0), reason: file.path);
        if (file.path.replaceAll('\\', '/').startsWith('assets/art/tips/')) {
          final tip = PathTip.values.byName(
            file.uri.pathSegments.last.split('.').first,
          );
          final (top, bottom) = tipVisibleVerticalBounds[tip]!;
          expect(
            top,
            closeTo(firstRow! / height, 1 / height),
            reason: tip.name,
          );
          expect(
            bottom,
            closeTo((lastRow + 1) / height, 1 / height),
            reason: tip.name,
          );
        }
        image.dispose();
        codec.dispose();
      }
    },
  );
}
