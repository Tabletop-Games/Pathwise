import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/entitlements.dart';
import 'package:pathwise/model/user_preferences.dart';

import '../support/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'debug capabilities persist separately from the player snapshot',
    () async {
      Set<Capability> persisted = {};
      final model = AppModel(
        snapshot: {},
        storage: MemoryStorage(),
        debugTools: true,
        saveDebugPremium: (value) async => persisted = value,
      );
      addTearDown(model.dispose);
      expect(await model.setDebugPremium(Capability.values.toSet()), isTrue);
      expect(model.capabilities, Capability.values.toSet());
      expect(persisted, model.capabilities);
      expect(model.ownedProducts, isEmpty);
      model.setTheme(PathwiseTheme.forestMint);
      expect(model.theme, PathwiseTheme.forestMint);
      final restored = AppModel(
        snapshot: model.snapshotMap(),
        storage: MemoryStorage(),
        debugPremium: persisted,
      );
      addTearDown(restored.dispose);
      expect(restored.capabilities, isEmpty);
      expect(await restored.setDebugPremium(persisted), isFalse);
      expect(await model.setDebugPremium({}), isTrue);
      expect(persisted, isEmpty);
      expect(model.theme, PathwiseTheme.field);
    },
  );
}
