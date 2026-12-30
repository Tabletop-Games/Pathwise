# Pathwise

Pathwise is an Android route puzzle by Tabletop Games. Connect numbered checkpoints in order and cover every tile once. Installed puzzles work offline.

[How to play](https://tabletop-games.github.io/Pathwise/play/start/) · [Documentation](https://tabletop-games.github.io/Pathwise/) · [Development](https://tabletop-games.github.io/Pathwise/development/development/) · [Changelog](https://tabletop-games.github.io/Pathwise/project/changelog/)

## Run locally

Use Flutter 3.50.1, JDK 21 and the Android SDK. Connect an Android device or start an emulator.

```sh
flutter pub get --enforce-lockfile
flutter run
flutter test --no-pub
```

Read [AGENTS.md](AGENTS.md) before contributing. The website source lives on [gh-pages](https://github.com/Tabletop-Games/Pathwise/tree/gh-pages/content).

## Source and licensing


Pathwise adapts the Flutter Android project, Provider MVVM structure, settings, persistence, haptics, named palette ideas and consent/cache advertising pattern from [shenmareparas/Chess at 5df12d7](https://github.com/shenmareparas/Chess/tree/5df12d74f00f8b9574c9424608dbf56635cd39b1). The adaptation started November 22, 2026. Pathwise generates its own puzzles and uses its own artwork.

Pathwise is distributed under [GNU GPL v3](LICENSE). The bundled Bricolage Grotesque font keeps its [SIL Open Font License](assets/fonts/OFL.txt).
