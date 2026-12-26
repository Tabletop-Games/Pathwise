import 'dart:io';

import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/native_achievements.dart';
import 'package:pathwise/ui/art/semantic_asset.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/export_play_games_achievements.dart OUTPUT_DIRECTORY',
    );
    exitCode = 64;
    return;
  }
  final output = Directory(args.single)..createSync(recursive: true);
  final metadata = StringBuffer();
  final mappings = StringBuffer();
  for (final (index, item) in nativeAchievements.indexed) {
    final icon = item.id;
    final result = Process.runSync('dwebp', [
      semanticAssetForNativeAchievement(item).path,
      '-resize',
      '512',
      '512',
      '-o',
      '${output.path}/$icon.png',
    ]);
    if (result.exitCode != 0) throw StateError(result.stderr.toString());
    // Google bulk import rejects commas in names and descriptions.
    metadata.writeln(
      [
        item.name.replaceAll(',', ''),
        item.description.replaceAll(',', ''),
        item.incremental ? 'True' : 'False',
        item.incremental ? item.target : '',
        item.hidden ? 'Hidden' : 'Revealed',
        economy.playGamesAchievementXp(item),
        index + 1,
      ].join(','),
    );
    mappings.writeln('${item.name.replaceAll(',', '')},$icon.png');
  }
  File('${output.path}/AchievementsMetadata.csv')
      .writeAsStringSync(metadata.toString());
  File('${output.path}/AchievementsIconsMappings.csv')
      .writeAsStringSync(mappings.toString());
}
