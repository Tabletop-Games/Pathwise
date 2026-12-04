import 'package:material_ui/material_ui.dart';

import 'art/game_assets.dart';

/// A bundled illustration decoded for its rendered size and device density.
class SemanticAssetImage extends StatelessWidget {
  const SemanticAssetImage(
    SemanticAsset asset, {
    this.size = 40,
    this.semanticLabel,
    this.fit = BoxFit.contain,
    super.key,
  }) : path = null,
       _asset = asset;

  /// For art addressed by path, for example tip variants from `tipAssetPath`.
  const SemanticAssetImage.path(
    String this.path, {
    this.size = 40,
    this.semanticLabel,
    this.fit = BoxFit.contain,
    super.key,
  }) : _asset = null;

  final SemanticAsset? _asset;
  final String? path;
  final double size;
  final String? semanticLabel;
  final BoxFit fit;

  String get _path => path ?? _asset!.path;

  @override
  Widget build(BuildContext context) {
    final decodePx = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(24, 512);
    final body = SizedBox.square(
      dimension: size,
      child: Image(
        image: ResizeImage(
          AssetImage(_path),
          width: decodePx,
          height: decodePx,
          policy: ResizeImagePolicy.fit,
        ),
        width: size,
        height: size,
        fit: fit,
        gaplessPlayback: true,
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: body);
    return Semantics(image: true, label: semanticLabel, child: body);
  }
}
