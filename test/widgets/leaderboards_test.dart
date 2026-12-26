import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/play_games.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/views/leaderboards_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

void main() {
  testWidgets('five distinct boards show local records at narrow widths', (
    tester,
  ) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {'rankedDay': '2000-01-01', 'rankedTime': 12345},
    );
    addTearDown(model.dispose);
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: model,
        child: const MaterialApp(home: LeaderboardsView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(model.rankedDailyTime, 0);
    final names = [
      PlayGames.daily,
      for (final m in [1, 3, 5]) PlayGames.attackName(m),
      PlayGames.coins,
    ];
    for (final name in names) {
      await tester.scrollUntilVisible(find.text(name), 120);
      expect(find.text(name), findsOneWidget);
      expect(PlayGames.boards[name], isNotEmpty);
    }
    expect(names.map((name) => PlayGames.boards[name]).toSet(), hasLength(5));
  });
}
