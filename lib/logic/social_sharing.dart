import 'package:flutter/services.dart';

abstract final class ShareLinks {
  static const playStore =
      'https://play.google.com/store/apps/details?id=com.shenmareparas.pathwise';
}

enum ShareDestination {
  android('More Apps'),
  whatsapp('WhatsApp'),
  x('X'),
  linkedin('LinkedIn'),
  telegram('Telegram');

  const ShareDestination(this.label);
  final String label;
}

abstract final class SharePromptPolicy {
  static const _earlyLevels = [10, 25, 50, 100, 250, 500, 1000];

  static bool levelMilestone(int level) =>
      _earlyLevels.contains(level) || (level > 1000 && level % 500 == 0);

  static int? lastLevelMilestone(int level) => level >= 1000
      ? level ~/ 500 * 500
      : _earlyLevels.where((milestone) => milestone <= level).lastOrNull;
}

final class ShareResult {
  const ShareResult._(this.heading, this.details, this.invitation);

  factory ShareResult.daily(
    String day, {
    required Duration time,
    required int hints,
    required bool newBest,
  }) {
    final date = DateTime.parse(day);
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return ShareResult._(
      'Pathwise Daily Challenge — ${date.day} ${months[date.month - 1]} ${date.year} UTC',
      'Solved in ${_duration(time)}. '
          'Used $hints ${hints == 1 ? 'hint' : 'hints'}.'
          '${newBest ? ' New personal best!' : ''}',
      'Think you can beat my time?',
    );
  }

  factory ShareResult.attack({
    required int score,
    required int puzzles,
    required bool newBest,
  }) => ShareResult._(
    newBest
        ? 'New Pathwise Time Attack personal best!'
        : 'Pathwise Time Attack',
    '$score points. Solved $puzzles ${puzzles == 1 ? 'puzzle' : 'puzzles'}.',
    'Think you can beat that?',
  );

  factory ShareResult.level({required int level, required int total}) =>
      ShareResult._(
        'Level $level cleared in Pathwise!',
        'Campaign progress: $total ${total == 1 ? 'level' : 'levels'} cleared.',
        'Can you catch up?',
      );

  factory ShareResult.achievement(String name, String description) =>
      ShareResult._(
        'Achievement unlocked: $name',
        description,
        'Think you can unlock it too?',
      );

  factory ShareResult.research(String name, int rank) => ShareResult._(
    'Research milestone: $name',
    'Reached rank $rank.',
    'What would you research first?',
  );

  factory ShareResult.collection({
    required String type,
    required int owned,
    required int total,
  }) => ShareResult._(
    'My Pathwise collection',
    'I have collected $owned of $total $type on Pathwise.',
    'How much of the collection can you unlock?',
  );

  final String heading, details, invitation;

  static String _duration(Duration time) {
    final minutes = time.inMinutes;
    final seconds = time.inSeconds.remainder(60);
    return minutes == 0 ? '${seconds}s' : '${minutes}m ${seconds}s';
  }
}

abstract final class ShareContentBuilder {
  /// These templates contain no nested URLs, emoji or player-entered text.
  static const xPostLimit = 280;
  static const xShortenedLinkLength = 23;
  static const _xBodyLimit = xPostLimit - xShortenedLinkLength - 2;

  static String caption(ShareResult result, ShareDestination destination) {
    final ShareResult(:heading, :details, :invitation) = result;
    return switch (destination) {
      ShareDestination.x => _xCaption(heading, details, invitation),
      ShareDestination.linkedin =>
        '$heading\n\n$details\n\nTry this route-drawing puzzle on Google Play.',
      ShareDestination.whatsapp => '$heading\n\n$details\n\n$invitation',
      ShareDestination.telegram => '$heading\n$details\n\n$invitation',
      ShareDestination.android => '$heading\n\n$details\n$invitation',
    };
  }

  static int _xWeight(String text) =>
      text.runes.fold(0, (sum, rune) => sum + (rune <= 127 ? 1 : 2));

  static String _xCaption(String heading, String details, String invitation) {
    final available = _xBodyLimit - 2 - _xWeight(invitation);
    final title = _xFit(heading, available);
    final body = _xFit(details, available - _xWeight(title));
    return [title, if (body.isNotEmpty) body, invitation].join('\n');
  }

  static String _xFit(String text, int budget) {
    if (_xWeight(text) <= budget) return text;
    if (budget < 2) return '';
    var count = 0;
    final body = StringBuffer();
    for (final rune in text.runes) {
      count += rune <= 127 ? 1 : 2;
      if (count > budget - 2) return '${body.toString().trimRight()}…';
      body.writeCharCode(rune);
    }
    return text;
  }

  static String message(ShareResult result, ShareDestination destination) =>
      '${caption(result, destination)}\n\n${ShareLinks.playStore}';

  static Uri? web(ShareResult result, ShareDestination destination) =>
      switch (destination) {
        ShareDestination.x => Uri.https('twitter.com', '/intent/tweet', {
          'text': caption(result, destination),
          'url': ShareLinks.playStore,
        }),
        ShareDestination.linkedin => Uri.https(
          'www.linkedin.com',
          '/sharing/share-offsite/',
          {'url': ShareLinks.playStore},
        ),
        ShareDestination.telegram => Uri.https('t.me', '/share/url', {
          'url': ShareLinks.playStore,
          'text': caption(result, destination),
        }),
        _ => null,
      };
}

class ShareDestinationService {
  const ShareDestinationService();

  static const _channel = MethodChannel('com.shenmareparas.pathwise/share');

  Future<bool> _open(String method, String content) async {
    try {
      return await _channel.invokeMethod<bool>(method, {'content': content}) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openWebPage(Uri uri) async {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return false;
    }
    return _open('web', uri.toString());
  }

  Future<void> copyMessage(ShareResult result, ShareDestination destination) =>
      Clipboard.setData(
        ClipboardData(text: ShareContentBuilder.message(result, destination)),
      );

  Future<void> copyLink() =>
      Clipboard.setData(const ClipboardData(text: ShareLinks.playStore));

  Future<bool> open(ShareResult result, ShareDestination destination) async {
    final message = ShareContentBuilder.message(result, destination);
    if (destination == ShareDestination.linkedin) {
      await copyMessage(result, destination);
    }
    final url = ShareContentBuilder.web(result, destination);
    if (url != null && await openWebPage(url)) return true;
    if (destination == ShareDestination.whatsapp &&
        await _open('whatsapp', message))
      return true;
    return _open('chooser', message);
  }
}
