import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/native_achievements.dart';
import 'package:pathwise/ui/art/semantic_asset.dart';

void main() {
  test(
    'every achievement including hidden milestones has exclusive art',
    () async {
      expect(
        nativeAchievementArt.keys,
        unorderedEquals(nativeAchievements.map((item) => item.id)),
      );
      final used = <SemanticAsset, String>{};
      final paths = <String>{};
      final images = <Digest>{};
      Future<void> check(String id, SemanticAsset asset) async {
        expect(used[asset], isNull, reason: '$id repeats ${used[asset]}');
        used[asset] = id;
        expect(paths.add(asset.path), isTrue, reason: id);
        final codec = await ui.instantiateImageCodec(
          File(asset.path).readAsBytesSync(),
          targetWidth: 44,
          targetHeight: 44,
        );
        final frame = await codec.getNextFrame();
        final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
        frame.image.dispose();
        codec.dispose();
        expect(
          images.add(sha256.convert(pixels)),
          isTrue,
          reason: 'Duplicate rendered badge for $id',
        );
      }

      for (final item in nativeAchievements) {
        await check(item.id, semanticAssetForNativeAchievement(item));
      }
      for (final award in Achievement.values) {
        await check(
          'automatic.${award.name}',
          semanticAssetForAchievement(award),
        );
      }
    },
  );
}
