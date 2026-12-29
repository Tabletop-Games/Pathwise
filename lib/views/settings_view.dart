import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../cloud/cloud_sync_service.dart';
import '../logic/ad_service.dart';
import '../logic/notification_service.dart';
import '../logic/social_sharing.dart';
import '../logic/update_service.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/game_state.dart';
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import '../viewmodels/statistics_viewmodel.dart';
import 'cloud_save_section.dart';
import 'components/brand_mark.dart';
import 'game_navigation.dart';
import 'level_one_demo.dart';
import 'play_games_view.dart';
import 'puzzle_view.dart';
import 'share_view.dart';

/// Shown in Settings. Keep in step with `pubspec.yaml`.
const _appVersion = '1.0.0';
final _privacyPolicy = Uri.tryParse(
  const String.fromEnvironment('PATHWISE_PRIVACY_POLICY_URL'),
);

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final ads = context.watch<AdService>();
    final cloud = context.watch<CloudSyncService?>();
    final p = context.palette;

    Widget section(String title, List<Widget> tiles) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Semantics(
              header: true,
              child: Text(title, style: GameText.heading(p)),
            ),
          ),
          GameCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.cardEdge),
                  tiles[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );

    final volumePercent = (model.soundVolume * 100).round();

    return Scaffold(
      bottomNavigationBar: const GameNavigation(tab: GameTab.home),
      appBar: AppBar(
        leading: pageBackButton(context),
        toolbarHeight: 56,
        titleSpacing: 0,
        title: const Text('Settings'),
      ),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 530),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  section('Audio & feedback', [
                    SwitchListTile(
                      secondary: const PathIcon(PathGlyph.sound),
                      title: const Text('Sound effects'),
                      value: model.soundEnabled,
                      onChanged: model.setSoundEnabled,
                    ),
                    if (model.soundEnabled)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Text('Volume', style: GameText.label(p)),
                            Expanded(
                              child: Semantics(
                                label: 'Sound volume',
                                child: Slider(
                                  value: model.soundVolume,
                                  semanticFormatterCallback: (value) =>
                                      '${(value * 100).round()} percent',
                                  onChanged: model.setSoundVolume,
                                  onChangeEnd: (value) => model.setSoundVolume(
                                    value,
                                    preview: true,
                                  ),
                                ),
                              ),
                            ),
                            Text('$volumePercent%', style: GameText.label(p)),
                          ],
                        ),
                      ),
                    SwitchListTile(
                      secondary: const PathIcon(PathGlyph.vibrate),
                      title: const Text('Haptic feedback'),
                      value: model.haptics,
                      onChanged: model.setHaptics,
                    ),
                  ]),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    _NotificationSettingsSection(model: model, palette: p),
                  section('Gameplay', [
                    ListTile(
                      leading: const PathIcon(PathGlyph.help),
                      title: const Text('How to play'),
                      trailing: const PathIcon(PathGlyph.chevron),
                      onTap: () => openLevelOneDemo(context),
                    ),
                    SwitchListTile(
                      secondary: const PathIcon(PathGlyph.share),
                      title: const Text('Suggest sharing achievements'),
                      value: model.suggestSharing,
                      onChanged: model.setSharingSuggestions,
                    ),
                  ]),
                  section('Account & data', [
                    if (cloud != null) const CloudSaveSection(compact: true),
                    ListTile(
                      leading: const PathIcon(PathGlyph.medal),
                      title: const Text('Achievements'),
                      subtitle: const Text('Rewards and Google Play sync'),
                      trailing: const PathIcon(PathGlyph.chevron),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PlayGamesView(),
                        ),
                      ),
                    ),
                  ]),
                  section('About & support', [
                    if (_privacyPolicy case final uri?
                        when uri.scheme == 'https' &&
                            uri.host.isNotEmpty &&
                            uri.userInfo.isEmpty)
                      ListTile(
                        leading: const PathIcon(PathGlyph.policy),
                        title: const Text('Privacy policy'),
                        trailing: const PathIcon(PathGlyph.external),
                        onTap: () async {
                          final opened = await const ShareDestinationService()
                              .openWebPage(uri);
                          if (!opened && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Couldn’t open the privacy policy.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    if (ads.canManagePrivacy)
                      ListTile(
                        leading: const PathIcon(PathGlyph.privacy),
                        title: const Text('Ad privacy'),
                        trailing: const PathIcon(PathGlyph.chevron),
                        onTap: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          if (!ads.privacyRequired) {
                            await ads.prepare(
                              canPresent: () =>
                                  context.mounted &&
                                  ModalRoute.isCurrentOf(context) == true,
                            );
                          }
                          if (!context.mounted) return;
                          if (ads.privacyRequired) {
                            if (ModalRoute.isCurrentOf(context) == true) {
                              await ads.privacyOptions();
                              if (context.mounted && ads.message != null) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text(ads.message!)),
                                );
                              }
                            }
                          } else {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  ads.message ?? 'Ad privacy options are not required in your region.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    if (defaultTargetPlatform == TargetPlatform.android)
                      const _CheckForUpdates(),
                    ListTile(
                      leading: const PathIcon(PathGlyph.tag),
                      title: const Text('Version'),
                      trailing: Semantics(
                        label: 'Version $_appVersion',
                        excludeSemantics: true,
                        child: Text(
                          _appVersion,
                          style: GameText.numeric(GameText.label(p)),
                        ),
                      ),
                    ),
                    AboutListTile(
                      applicationName: 'Pathwise',
                      applicationVersion: _appVersion,
                      icon: const PathIcon(PathGlyph.info),
                      applicationIcon: BrandMark(
                        background: Theme.of(context).colorScheme.primary,
                        ink: Theme.of(context).colorScheme.onPrimary,
                      ),
                      aboutBoxChildren: const [
                        Text(
                          'A route puzzle by Tabletop Games. Draw one continuous '
                          'path through every tile, visiting checkpoints in order.',
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Play an endless campaign, a three-puzzle Daily Challenge, '
                          'or race the clock in Time Attack.',
                        ),
                      ],
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatisticsView extends StatelessWidget {
  const StatisticsView({super.key});

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final summary = StatisticsSummary.fromModel(model);
    final highContrast =
        palette == BoardPalette.palettes[PathwiseTheme.signal] ||
        palette == BoardPalette.palettes[PathwiseTheme.amoledCarbon];
    String days(int count) => count == 1 ? '1 day' : '$count days';
    String score(int value) => value > 0 ? '$value' : 'Not played';
    final milestone = SharePromptPolicy.lastLevelMilestone(
      model.highestUnlocked - 1,
    );

    return Scaffold(
      bottomNavigationBar: const GameNavigation(tab: GameTab.home),
      appBar: AppBar(
        leading: pageBackButton(context),
        toolbarHeight: 56,
        titleSpacing: 0,
        title: const Text('Statistics'),
      ),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 530),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  _ChapterSummary(summary: summary, palette: palette),
                  const SizedBox(height: GameTokens.gap),
                  StatGroupCard(
                    items: [
                      StatItem(
                        value: '${summary.totalSolved}',
                        label: 'Puzzles solved',
                      ),
                      StatItem(
                        value: '${summary.hintFree}',
                        label: 'Hint-free solves',
                      ),
                      StatItem(
                        value: formatTime(summary.playTime),
                        label: 'Play time',
                      ),
                    ],
                  ),
                  const SizedBox(height: GameTokens.gap),
                  _StatsSection(
                    art: SemanticAsset.journeyCompass,
                    title: 'Campaign',
                    palette: palette,
                    rows: [
                      ('Levels completed', '${summary.levelsSolved}'),
                      (
                        'Stars',
                        '${summary.totalStars} of ${summary.possibleStars}',
                      ),
                      if (summary.bestLevelTime case final best?)
                        ('Fastest clear', formatTime(best)),
                    ],
                    footer: _StarDistribution(
                      summary: summary,
                      palette: palette,
                      highContrast: highContrast,
                    ),
                  ),
                  const SizedBox(height: GameTokens.gap),
                  _StatsSection(
                    art: SemanticAsset.dailyChallenge,
                    title: 'Daily Challenge',
                    palette: palette,
                    rows: [
                      ('Completed', '${summary.dailySolved}'),
                      ('Current streak', days(summary.dayStreak)),
                      ('Best streak', days(summary.longestPlayStreak)),
                      (
                        'Best completion time',
                        summary.bestDailyTime == null
                            ? 'Not played'
                            : formatTime(summary.bestDailyTime!),
                      ),
                    ],
                  ),
                  const SizedBox(height: GameTokens.gap),
                  _StatsSection(
                    art: SemanticAsset.timeAttack,
                    title: 'Time Attack',
                    palette: palette,
                    rows: [
                      ('1 minute', score(summary.attackBest1m)),
                      ('3 minutes', score(summary.attackBest3m)),
                      ('5 minutes', score(summary.attackBest5m)),
                      (
                        'Most puzzles in one run',
                        summary.attackHighestClears > 0
                            ? '${summary.attackHighestClears}'
                            : 'Not played',
                      ),
                    ],
                    footer: summary.recentAttackRuns.isEmpty
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Recent runs',
                                style: GameText.label(palette),
                              ),
                              for (final (index, run)
                                  in summary.recentAttackRuns.indexed)
                                _Stat(
                                  '${index == 0 ? 'Latest' : '#${index + 1}'} · ${run.minutes} min · ${run.clears.length} solved',
                                  '${run.score} points',
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: GameTokens.gap),
                  _StatsSection(
                    art: SemanticAsset.themesForever,
                    title: 'Collection',
                    palette: palette,
                    rows: [
                      (
                        'Themes',
                        '${summary.ownedThemes} of ${summary.totalThemes}',
                      ),
                      (
                        'Path tips',
                        '${summary.ownedTips} of ${summary.totalTips}',
                      ),
                    ],
                    footer:
                        milestone != null &&
                            model.result(PuzzleId.level(milestone)) != null
                        ? ShareResultButton(
                            result: ShareResult.level(
                              level: milestone,
                              total: model.levelsSolved,
                            ),
                            label: 'Share milestone',
                          )
                        : null,
                  ),
                  const SizedBox(height: GameTokens.gap),
                  _AchievementsSummaryCard(summary: summary, palette: palette),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Chapter 1 · First Light", "4 of 25 puzzles complete" and the next level.
class _ChapterSummary extends StatelessWidget {
  const _ChapterSummary({required this.summary, required this.palette});

  final StatisticsSummary summary;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    return GameCard(
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(
                    themeBackground(
                      context.select<AppModel, PathwiseTheme>(
                        (model) => model.theme,
                      ),
                    ),
                  ),
                  fit: BoxFit.cover,
                  alignment: Alignment.bottomCenter,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      palette.surface,
                      palette.surface.withValues(alpha: .92),
                      palette.surface.withValues(alpha: .42),
                    ],
                    stops: const [0, .56, 1],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SemanticAssetImage(SemanticAsset.journeyCompass, size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chapter ${summary.chapter + 1} · ${summary.chapterTitle}',
                            style: GameText.heading(palette),
                          ),
                          Text(
                            '${summary.chapterCompleted} of ${summary.chapterTotal} puzzles complete',
                            style: GameText.numeric(GameText.body(palette)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                GameBar(value: summary.chapterProgress, height: 7),
                const SizedBox(height: 6),
                Text(
                  'Next level · ${summary.currentLevel}',
                  style: GameText.numeric(GameText.label(palette)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One statistics section: a title and label/value rows, each on one line
/// with the value never truncated, plus an optional footer.
class _StatsSection extends StatelessWidget {
  const _StatsSection({
    required this.art,
    required this.title,
    required this.palette,
    required this.rows,
    this.footer,
  });

  final SemanticAsset art;
  final String title;
  final BoardPalette palette;
  final List<(String, String)> rows;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return GameCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(art: art, title: title, palette: palette),
          const SizedBox(height: 6),
          for (final (label, value) in rows)
            Semantics(
              label: '$label: $value',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(child: Text(label, style: GameText.body(palette))),
                    const SizedBox(width: 8),
                    Text(
                      value,
                      textAlign: TextAlign.end,
                      style: GameText.numeric(
                        GameText.heading(palette)
                            .copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (footer != null) ...[const SizedBox(height: 6), footer!],
        ],
      ),
    );
  }
}

class _StarDistribution extends StatelessWidget {
  const _StarDistribution({
    required this.summary,
    required this.palette,
    required this.highContrast,
  });

  final StatisticsSummary summary;
  final BoardPalette palette;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    final counts = [
      (3, summary.threeStar),
      (2, summary.twoStar),
      (1, summary.oneStar),
      (0, summary.zeroStar),
    ];
    return Row(
      children: [
        for (var i = 0; i < counts.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              label:
                  '${counts[i].$2} ${counts[i].$2 == 1 ? 'level' : 'levels'} with ${counts[i].$1} ${counts[i].$1 == 1 ? 'star' : 'stars'}',
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: BoxDecoration(
                  color: palette.quiet,
                  borderRadius: BorderRadius.circular(
                    GameTokens.innerRadius(
                      GameTokens.cardRadius,
                      GameTokens.spaceSm,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${counts[i].$1}',
                          style: GameText.numeric(GameText.caption(palette)),
                        ),
                        const SizedBox(width: 2),
                        RatingStar(
                          earned: counts[i].$1 > 0,
                          size: 13,
                          highContrast: highContrast,
                          palette: palette,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${counts[i].$2}',
                      style: GameText.numeric(GameText.label(palette)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AchievementsSummaryCard extends StatelessWidget {
  const _AchievementsSummaryCard({
    required this.summary,
    required this.palette,
  });

  final StatisticsSummary summary;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final claimable = summary.achievementsToClaim;
    return GameCard(
      padding: const EdgeInsets.all(GameTokens.spaceSm),
      semanticLabel:
          'Achievements, ${summary.achievementsEarned} of ${summary.achievementsTotal} earned. Open Achievements',
      onTap: () => Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const PlayGamesView())),
      child: Row(
        children: [
          const SemanticAssetImage(SemanticAsset.achievementTrophy, size: 40),
          const SizedBox(width: GameTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Achievements', style: GameText.heading(palette)),
                Text(
                  claimable > 0
                      ? '${summary.achievementsEarned} of ${summary.achievementsTotal} earned · $claimable to claim'
                      : '${summary.achievementsEarned} of ${summary.achievementsTotal} earned',
                  style: GameText.body(palette),
                ),
              ],
            ),
          ),
          PathIcon(PathGlyph.chevron, color: palette.mutedInk),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.art,
    required this.title,
    required this.palette,
  });

  final SemanticAsset art;
  final String title;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SemanticAssetImage(art, size: 22),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            color: palette.ink,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
      ),
    ],
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.title, this.value);

  final String title, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(title)),
        Text(value, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

class _CheckForUpdates extends StatefulWidget {
  const _CheckForUpdates();

  @override
  State<_CheckForUpdates> createState() => _CheckForUpdatesState();
}

class _CheckForUpdatesState extends State<_CheckForUpdates> {
  final _updates = UpdateService();
  bool _checking = false;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const PathIcon(PathGlyph.update),
    title: const Text('Check for updates'),
    subtitle: _checking ? const Text('Checking Google Play…') : null,
    trailing: const PathIcon(PathGlyph.chevron),
    onTap: _checking
        ? null
        : () async {
            setState(() => _checking = true);
            final messenger = ScaffoldMessenger.of(context);
            final outcome = await _updates.checkAndApply();
            if (!mounted) return;
            setState(() => _checking = false);
            final message = switch (outcome) {
              AppUpdateOutcome.upToDate => 'Pathwise is up to date.',
              AppUpdateOutcome.downloaded => 'Update installed.',
              AppUpdateOutcome.started => 'Update started.',
              AppUpdateOutcome.notCompleted => 'Update cancelled.',
              AppUpdateOutcome.unavailable =>
                'Google Play updates are unavailable right now.',
              AppUpdateOutcome.unsupported =>
                'Updates are only supported on Android.',
            };
            messenger.showSnackBar(SnackBar(content: Text(message)));
          },
  );
}

class _NotificationSettingsSection extends StatelessWidget {
  const _NotificationSettingsSection({
    required this.model,
    required this.palette,
  });

  final AppModel model;
  final BoardPalette palette;

  String _formatMinutes(BuildContext context, int minutes) {
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return time.format(context);
  }

  @override
  Widget build(BuildContext context) {
    final notifications = context.watch<NotificationService?>();
    if (notifications == null) return const SizedBox.shrink();
    final prefs = model.notificationPreferences;
    final permitted = notifications.permissionGranted;
    final learnedMinutes = notifications.adaptiveMinutesFor(prefs);

    Future<void> toggleMaster(bool value) async {
      if (value && !permitted && !prefs.permissionAsked) {
        final granted = await notifications.requestPermission();
        model.updateNotificationPreferences((p) {
          p.permissionAsked = true;
          p.enabled = granted;
        });
        return;
      }
      model.updateNotificationPreferences((p) => p.enabled = value);
    }

    Future<void> pickPreferredTime() async {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: prefs.preferredMinutes ~/ 60,
          minute: prefs.preferredMinutes % 60,
        ),
      );
      if (picked != null && context.mounted) {
        model.updateNotificationPreferences(
          (p) => p.preferredMinutes = picked.hour * 60 + picked.minute,
        );
      }
    }

    Future<void> pickQuietHours() async {
      final start = await showTimePicker(
        context: context,
        helpText: 'Quiet hours start',
        initialTime: TimeOfDay(
          hour: prefs.quietStartMinutes ~/ 60,
          minute: prefs.quietStartMinutes % 60,
        ),
      );
      if (start == null || !context.mounted) return;
      final end = await showTimePicker(
        context: context,
        helpText: 'Quiet hours end',
        initialTime: TimeOfDay(
          hour: prefs.quietEndMinutes ~/ 60,
          minute: prefs.quietEndMinutes % 60,
        ),
      );
      if (end != null && context.mounted) {
        model.updateNotificationPreferences((p) {
          p.quietStartMinutes = start.hour * 60 + start.minute;
          p.quietEndMinutes = end.hour * 60 + end.minute;
        });
      }
    }

    final tiles = <Widget>[
      SwitchListTile(
        secondary: const PathIcon(PathGlyph.bell),
        title: const Text('Reminders'),
        subtitle: !permitted && prefs.permissionAsked
            ? const Text('Notifications are turned off for Pathwise in Android')
            : Text(
                prefs.enabled && permitted
                    ? 'On'
                    : 'Off. Turn on for Daily Challenge and streak reminders',
              ),
        value: prefs.enabled && permitted,
        onChanged: toggleMaster,
      ),
      if (!permitted && prefs.permissionAsked)
        ListTile(
          title: const Text('Open Android notification settings'),
          subtitle: const Text('Allow notifications to get reminders'),
          trailing: ActionPill(
            label: 'Open',
            onTap: notifications.openSystemSettings,
          ),
        ),
      if (prefs.enabled && permitted) ...[
        SwitchListTile(
          title: const Text('Daily Challenge reminder'),
          value: prefs.dailyReminder,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.dailyReminder = v),
        ),
        SwitchListTile(
          title: const Text('Streak reminder'),
          value: prefs.streakReminder,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.streakReminder = v),
        ),
        SwitchListTile(
          title: const Text('Reward reminders'),
          value: prefs.rewardReminder,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.rewardReminder = v),
        ),
        SwitchListTile(
          title: const Text('New campaign puzzles'),
          value: prefs.contentReminder,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.contentReminder = v),
        ),
        SwitchListTile(
          title: const Text('Occasional puzzle reminders'),
          value: prefs.inviteReminder,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.inviteReminder = v),
        ),
        SwitchListTile(
          title: const Text('Adaptive timing'),
          subtitle: Text(
            prefs.adaptiveTiming
                ? 'Based on when you play (${_formatMinutes(context, learnedMinutes)})'
                : 'Uses your preferred time',
          ),
          value: prefs.adaptiveTiming,
          onChanged: (v) =>
              model.updateNotificationPreferences((p) => p.adaptiveTiming = v),
        ),
        ListTile(
          title: const Text('Preferred reminder time'),
          trailing: Text(
            _formatMinutes(context, prefs.preferredMinutes),
            style: TextStyle(
              color: palette.mutedInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          onTap: pickPreferredTime,
        ),
        ListTile(
          title: const Text('Quiet hours'),
          trailing: Text(
            '${_formatMinutes(context, prefs.quietStartMinutes)} – ${_formatMinutes(context, prefs.quietEndMinutes)}',
            style: TextStyle(
              color: palette.mutedInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          onTap: pickQuietHours,
        ),
      ],
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Semantics(
              header: true,
              child: Text('Notifications', style: GameText.heading(palette)),
            ),
          ),
          GameCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: palette.cardEdge),
                  tiles[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
