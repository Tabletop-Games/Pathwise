import 'dart:io';

import 'package:flutter/services.dart';

Future<void> loadMaterialFont() async {
  // Icons render as boxes unless the Material icon font is loaded.
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++, dir = dir.parent) {
    final icons = File(
      '${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
      return;
    }
    if (dir.path == dir.parent.path) break;
  }
  throw StateError('Material icon font missing from Flutter SDK');
}
