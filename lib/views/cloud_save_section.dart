import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../cloud/cloud_save_format.dart';
import '../cloud/cloud_sync_service.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'game_navigation.dart';

String _when(DateTime? time) {
  if (time == null) return 'Not synced yet';
  final now = DateTime.now();
  final two = (int v) => v.toString().padLeft(2, '0');
  final clock = '${two(time.hour)}:${two(time.minute)}';
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  if (sameDay) return 'Last synced today at $clock';
  return 'Last synced ${time.day}/${time.month}/${time.year} at $clock';
}

String _statusLine(CloudSyncService cloud) => switch (cloud.status) {
  _ when !cloud.deviceSaveReadable && cloud.signedIn =>
    cloud.message ?? 'Restore a cloud save to recover progress on this device.',
  CloudSyncStatus.unsupported => 'Cloud save isn’t available on this device.',
  CloudSyncStatus.signedOut => 'Not signed in. Progress is saved on this device only. Sign in to back it up.',
  CloudSyncStatus.idle =>
    cloud.signedIn
        ? (cloud.message ??
              (cloud.lastSynced == null
                  ? 'Signed in to ${cloud.providerName}.'
                  : 'Backed up with ${cloud.providerName}.'))
        : 'Not signed in. Progress is saved on this device only.',
  CloudSyncStatus.syncing => 'Syncing your progress…',
  CloudSyncStatus.waitingForNetwork =>
    'Offline. Your progress will sync when a connection is available.',
  CloudSyncStatus.conflict =>
    'This device and the cloud have different progress. Choose which to keep.',
  CloudSyncStatus.damaged =>
    cloud.message ?? 'Your cloud save could not be read.',
  CloudSyncStatus.error => cloud.message ?? 'Sync failed. Try again later.',
};

Future<void> openCloudSave(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          bottomNavigationBar: const GameNavigation(tab: GameTab.home),
          appBar: AppBar(
            leading: pageBackButton(context),
            title: const Text('Cloud save'),
          ),
          body: const SizedBox.expand(
            child: AtmosphericBackdrop(
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(GameTokens.spaceMd),
                  child: CloudSaveSection(),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// Settings → Cloud save. Shows status and offers sign-in, sync, restore and
/// sign-out. It never shows identifiers, tokens or raw errors.
class CloudSaveSection extends StatelessWidget {
  const CloudSaveSection({this.compact = false, super.key});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudSyncService?>();
    if (cloud == null) return const SizedBox.shrink();
    if (compact) {
      final status = switch (cloud.status) {
        CloudSyncStatus.unsupported => 'Unavailable on this device',
        CloudSyncStatus.signedOut => 'Not signed in. Saved on this device',
        CloudSyncStatus.idle =>
          cloud.signedIn
              ? _when(cloud.lastSynced)
              : 'Not signed in. Saved on this device',
        CloudSyncStatus.syncing => 'Syncing…',
        CloudSyncStatus.waitingForNetwork => 'Offline. Will sync later',
        CloudSyncStatus.conflict => 'Choose which progress to keep',
        CloudSyncStatus.damaged => 'Cloud save could not be read',
        CloudSyncStatus.error => 'Sync failed. Open to try again',
      };
      return ListTile(
        key: const ValueKey('cloud-save-entry'),
        leading: const PathIcon(PathGlyph.cloud),
        title: const Text('Cloud save'),
        subtitle: Text(status),
        trailing: const PathIcon(PathGlyph.chevron),
        onTap: () => openCloudSave(context),
      );
    }
    final busy = cloud.status == CloudSyncStatus.syncing;
    final p = context.palette;
    final tiles = <Widget>[
      ListTile(
        key: const ValueKey('cloud-save-status'),
        leading: IconTheme(
          data: IconThemeData(color: p.route),
          child: const PathIcon(PathGlyph.cloud),
        ),
        subtitle: Text(
          cloud.signedIn
              ? '${_statusLine(cloud)}\n${_when(cloud.lastSynced)}'
              : _statusLine(cloud),
          style: TextStyle(color: p.mutedInk),
        ),
        minVerticalPadding: GameTokens.spaceSm,
      ),
      if (cloud.status != CloudSyncStatus.unsupported && !cloud.signedIn)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GameTokens.spaceSm,
            0,
            GameTokens.spaceSm,
            GameTokens.spaceSm,
          ),
          child: GameButton(
            cornerRadius: GameTokens.innerRadius(
              GameTokens.cardRadius,
              GameTokens.spaceSm,
            ),
            label: 'Sign in to back up progress',
            loading: busy,
            onPressed: busy ? null : cloud.signIn,
          ),
        ),
      if (cloud.signedIn) ...[
        ListTile(
          key: const ValueKey('cloud-sync-now'),
          leading: const PathIcon(PathGlyph.sync),
          title: const Text('Sync now'),
          subtitle: busy ? const Text('Syncing…') : null,
          enabled: !busy,
          onTap: busy ? null : () => cloud.syncNow(),
        ),
        ListTile(
          key: const ValueKey('cloud-restore'),
          leading: const PathIcon(PathGlyph.download),
          title: const Text('Restore progress from cloud'),
          enabled: !busy,
          onTap: busy ? null : () => _confirmRestore(context, cloud),
        ),
        ListTile(
          key: const ValueKey('cloud-sign-out'),
          leading: const PathIcon(PathGlyph.cloudOff),
          title: const Text('Stop cloud sync on this device'),
          enabled: !busy,
          onTap: busy ? null : () => _confirmSignOut(context, cloud),
        ),
      ],
      if (cloud.hasBackup)
        ListTile(
          key: const ValueKey('cloud-restore-backup'),
          leading: const PathIcon(PathGlyph.history),
          title: const Text('Restore the previous device save'),
          subtitle: const Text(
            'Use the copy this device kept before its last replacement.',
          ),
          onTap: busy ? null : () => _confirmBackup(context, cloud),
        ),
    ];
    return GameCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0 && tiles[i] is ListTile)
              Divider(height: 1, color: p.cardEdge),
            tiles[i],
          ],
        ],
      ),
    );
  }

  Future<void> _confirmRestore(
    BuildContext context,
    CloudSyncService cloud,
  ) async {
    final confirmed = await _ask(
      context,
      title: 'Restore from cloud?',
      body: 'This device’s progress will be replaced by your cloud save. The current device progress is kept as a backup.',
      action: 'Restore',
    );
    if (confirmed) await cloud.restoreFromCloud();
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    CloudSyncService cloud,
  ) async {
    final confirmed = await _ask(
      context,
      title: 'Stop cloud sync?',
      body: 'Your progress stays on this device. Sign in again to resume syncing. Change your Google account in the device settings.',
      action: 'Stop syncing',
    );
    if (confirmed) await cloud.signOut();
  }

  Future<void> _confirmBackup(
    BuildContext context,
    CloudSyncService cloud,
  ) async {
    final confirmed = await _ask(
      context,
      title: 'Restore the previous save?',
      body: 'The progress this device had before its last replacement will return.',
      action: 'Restore',
    );
    if (confirmed) await cloud.restoreBackup();
  }
}

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async {
  final result = await showGameDialog<bool>(
    context,
    builder: (dialog) => GameDialog(
      title: title,
      body: body,
      actions: [
        ActionPill(label: 'Cancel', onTap: () => Navigator.pop(dialog, false)),
        ActionPill(
          label: action,
          tone: ActionTone.primary,
          onTap: () => Navigator.pop(dialog, true),
        ),
      ],
    ),
  );
  return result == true;
}

/// Opens the conflict dialog whenever sync needs the player's decision. It
/// sits above the Navigator, so it uses the navigator key.
class CloudChoiceWatcher extends StatefulWidget {
  const CloudChoiceWatcher({
    required this.navigatorKey,
    required this.cloud,
    required this.child,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final CloudSyncService? cloud;
  final Widget? child;

  @override
  State<CloudChoiceWatcher> createState() => _CloudChoiceWatcherState();
}

class _CloudChoiceWatcherState extends State<CloudChoiceWatcher> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    widget.cloud?.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(covariant CloudChoiceWatcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cloud != widget.cloud) {
      oldWidget.cloud?.removeListener(_changed);
      widget.cloud?.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    widget.cloud?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final cloud = widget.cloud;
    if (cloud == null || cloud.choice == null || _showing) return;
    _showing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = widget.navigatorKey.currentContext;
      if (!mounted ||
          context == null ||
          cloud != widget.cloud ||
          cloud.choice == null) {
        _showing = false;
        return;
      }
      showGameDialog<void>(
        context,
        builder: (dialog) => _ConflictDialog(cloud: cloud),
      ).whenComplete(() => _showing = false);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const SizedBox.shrink();
}

class _ConflictDialog extends StatefulWidget {
  const _ConflictDialog({required this.cloud});

  final CloudSyncService cloud;

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  bool _choosing = false;
  bool _failed = false;

  Future<void> _choose(bool keepDevice) async {
    if (_choosing) return;
    setState(() {
      _choosing = true;
      _failed = false;
    });
    try {
      await widget.cloud.resolveChoice(keepDevice: keepDevice);
    } catch (_) {
      // Keep both options available after a failed local backup or sync.
    } finally {
      if (mounted) {
        if (widget.cloud.choice == null) {
          Navigator.pop(context);
        } else {
          setState(() {
            _choosing = false;
            _failed = true;
          });
        }
      }
    }
  }

  Widget _summary(BuildContext context, String title, SaveSummary summary) {
    return GameCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InfoChip(
                icon: SemanticAssetImage(SemanticAsset.coin, size: 16),
                label: '${summary.coins}',
              ),
              InfoChip(
                icon: SemanticAssetImage(SemanticAsset.hint, size: 16),
                label: '${summary.hints}',
              ),
              InfoChip(
                icon: SemanticAssetImage(
                  SemanticAsset.journeyCompass,
                  size: 16,
                ),
                label: '${summary.levelsSolved} solved',
              ),
              InfoChip(
                icon: SemanticAssetImage(
                  SemanticAsset.achievementTrophy,
                  size: 16,
                ),
                label: 'Level ${summary.highestLevel}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final choice = widget.cloud.choice;
    if (choice == null) return const SizedBox.shrink();
    final saved = DateTime.fromMillisecondsSinceEpoch(choice.cloud.savedAt);
    return GameDialog(
      title: 'Choose your progress',
      body: 'Coins and purchases from two devices can’t be combined safely. The other copy is kept as a backup on this device.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _summary(context, 'This device', choice.device),
          const SizedBox(height: 8),
          _summary(
            context,
            'Cloud save (${saved.day}/${saved.month}/${saved.year})',
            choice.cloud,
          ),
          if (_failed) ...[
            const SizedBox(height: GameTokens.spaceXs),
            Semantics(
              liveRegion: true,
              child: Text(
                widget.cloud.message ??
                    'Couldn’t finish restoring progress. Try again.',
              ),
            ),
          ],
        ],
      ),
      actions: [
        GameButton(
          label: 'Later',
          expand: false,
          variant: GameButtonVariant.tertiary,
          onPressed: _choosing ? null : () => Navigator.pop(context),
        ),
        GameButton(
          label: 'Use cloud save',
          expand: false,
          variant: GameButtonVariant.secondary,
          onPressed: _choosing ? null : () => _choose(false),
        ),
        GameButton(
          label: 'Keep this device',
          expand: false,
          onPressed: _choosing ? null : () => _choose(true),
        ),
      ],
    );
  }
}
