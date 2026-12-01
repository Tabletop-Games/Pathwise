import 'package:material_ui/material_ui.dart';

import '../logic/social_sharing.dart';
import '../ui/art/control_art.dart';

class ShareResultButton extends StatelessWidget {
  const ShareResultButton({
    super.key,
    required this.result,
    this.label = 'Share result',
  });

  final ShareResult result;
  final String label;

  @override
  Widget build(BuildContext context) {
    void open() =>
        const ShareDestinationService().open(result, ShareDestination.android);
    return TextButton.icon(
      onPressed: open,
      icon: const PathIcon(ControlGlyph.share),
      label: Text(label),
    );
  }
}
