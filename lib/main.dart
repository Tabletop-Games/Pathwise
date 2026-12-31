import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud/cloud_save_provider.dart';
import 'cloud/cloud_sync_service.dart';
import 'cloud/key_value_store.dart';
import 'logic/achievement_sync.dart';
import 'logic/ad_service.dart';
import 'logic/attack_clock.dart';
import 'logic/billing_service.dart';
import 'logic/catalogue_runtime.dart';
import 'logic/connectivity_service.dart';
import 'logic/game_state_storage.dart';
import 'logic/notification_service.dart';
import 'logic/play_games.dart';
import 'model/app_model.dart';
import 'model/app_themes.dart';
import 'model/entitlements.dart';
import 'model/game_state.dart';
import 'model/progression.dart';
import 'model/user_preferences.dart';
import 'ui/art/game_assets.dart';
import 'ui/game_components.dart';
import 'views/campaign_journey_view.dart';
import 'views/cloud_save_section.dart';
import 'views/connection_view.dart';
import 'views/fortune_view.dart';
import 'views/main_menu_view.dart';
import 'views/progression_view.dart';
import 'views/streak_view.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 200;
  final boardReady = GameAssetCache.instance.preloadBoard();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Pathwise',
    ], await rootBundle.loadString('LICENSE'));
    yield LicenseEntryWithLineBreaks([
      'Bricolage Grotesque',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final storage = GameStateStorage();
  final clock = AttackClock();
  final connectivity = ConnectivityService(probe: () => probeInternet());
  final keyValues = PreferencesKeyValueStore();
  final session = AppSession(storage);
  session.cloud = CloudSyncService(
    provider: cloudProviderFor(keyValues),
    store: keyValues,
    prefix: kDebugMode ? 'pathwise.debug.cloud' : 'pathwise.cloud',
    providerName: kDebugMode && !PlayGames.enabled
        ? 'a local test save'
        : 'Google Play Games',
    snapshot: () => session.model.snapshotMap(),
    apply: session.replaceModel,
    isOnline: () => connectivity.online,
    isDeviceSaveReadable: () => !storage.isProtected,
  );
  session.connectivity = connectivity;
  final clockSync = clock.sync();
  Map<String, dynamic>? snapshot;
  try {
    snapshot = await storage.load();
  } catch (_) {
    storage.protect();
  }
  final prefs = snapshot?['preferences'];
  final theme = prefs is Map<String, dynamic>
      ? UserPreferences.fromJson(prefs).theme
      : PathwiseTheme.field;
  const debugPremiumKey = 'pathwise.debug.premium.overrides';
  Set<Capability> debugPremium = {};
  Future<AppModel> initialize() async {
    if (kDebugMode) {
      final names = (await keyValues.getString(debugPremiumKey))?.split(',');
      debugPremium = Capability.values
          .where((c) => names?.contains(c.name) ?? false)
          .toSet();
    }
    // The catalogue outlives AppModel so a cloud restore keeps installed packs.
    final catalogue = await CatalogueRuntime.open(
      isOnline: () => connectivity.online,
    );
    await Future.wait<void>([clockSync, boardReady]);
    session.buildModel = (snapshot) => AppModel(
      storage: storage,
      snapshot: snapshot,
      bootTime: clock.read,
      submitAttack: PlayGames.submitTimeAttackScore,
      debugTools: kDebugMode,
      debugPremium: debugPremium,
      saveDebugPremium: kDebugMode
          ? (values) async {
              await keyValues.setString(
                debugPremiumKey,
                values.map((c) => c.name).join(','),
              );
              debugPremium = values;
            }
          : null,
      debugLevelAccess: kDebugMode,
      connectivity: connectivity,
      catalogue: catalogue.catalogue,
      catalogueSync: catalogue.sync,
      onPersisted: session.cloud.localChanged,
    );
    final AppModel model;
    try {
      if (snapshot == null) throw StateError('Save could not be loaded');
      model = session.buildModel(snapshot);
    } catch (_) {
      storage.protect();
      final recovery = session.buildModel({})..storageError = true;
      session.attach(recovery);
      return recovery;
    }
    await GameAssetCache.instance.preloadTip(model.equippedTip);
    session.attach(model);
    return model;
  }

  WidgetsBinding.instance.deferFirstFrame();
  runApp(
    PathwiseStartup(
      theme: theme,
      clock: clock,
      initialize: initialize,
      onReady: WidgetsBinding.instance.allowFirstFrame,
      session: session,
    ),
  );
}

/// Chooses the save provider. Release builds without Play Games configuration
/// run with sync off. Debug builds without it use a local fake, so the debug
/// package never reaches a production Play Games project.
CloudSaveProvider cloudProviderFor(KeyValueStore store) {
  if (PlayGames.enabled) return PlayGamesCloudSaves(enabled: PlayGames.enabled);
  if (kReleaseMode) return const UnsupportedCloudSaves();
  return FakeCloudSaves(store: store, key: 'pathwise.debug.fakecloud.v1');
}

/// Owns the current [AppModel] and the services that outlive it. A cloud
/// restore builds a new model and the UI rebuilds around it.
class AppSession extends ChangeNotifier {
  AppSession(this.storage);

  final GameStateStorage storage;
  AppModel? _model;
  int generation = 0;
  late ConnectivityService connectivity;
  late CloudSyncService cloud;
  late AppModel Function(Map<String, dynamic> snapshot) buildModel;

  AppModel get model => _model!;

  void attach(AppModel model) {
    _model = model;
  }

  /// Replaces the device save with [payload] and rebuilds the app on it.
  Future<bool> replaceModel(Map<String, dynamic> payload) async {
    final old = _model;
    AppModel? candidate;
    try {
      if (!GameStateStorage.supported(payload)) {
        return false;
      }
      final next = buildModel(payload);
      candidate = next;
      if (storage.isProtected) {
        final data = next.snapshotMap();
        await storage.persist(data, jsonEncode(data), recovering: true);
      } else if (!await next.flush()) {
        next.dispose();
        return false;
      }
    } catch (_) {
      candidate?.dispose();
      return false;
    }
    _model = candidate;
    generation++;
    notifyListeners();
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return true;
  }
}

/// Root of the running app once the save has loaded. Starts connectivity and
/// cloud sync, and reacts to lifecycle changes.
/// Disables Android overscroll stretch and glow indicators application-wide
/// while keeping clamping physics, inertial flings, and programmatic scrolls.
class PathwiseScrollBehavior extends MaterialScrollBehavior {
  const PathwiseScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

class PathwiseRoot extends StatefulWidget {
  const PathwiseRoot({required this.session, this.clock, super.key});

  final AppSession session;
  final AttackClock? clock;

  @override
  State<PathwiseRoot> createState() => _PathwiseRootState();
}

class _PathwiseRootState extends State<PathwiseRoot>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.connectivity.addListener(_connectivityChanged);
    widget.session.addListener(_sessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.session.connectivity.start());
      unawaited(widget.session.cloud.start());
    });
  }

  void _connectivityChanged() {
    if (widget.session.connectivity.online) {
      widget.session.cloud.scheduleSync(urgent: true);
    }
  }

  void _sessionChanged() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    widget.session.connectivity.setForeground(active);
    if (!active) {
      // Push pending progress out before the process can be suspended.
      unawaited(widget.session.cloud.syncNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.connectivity.removeListener(_connectivityChanged);
    widget.session.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ChangeNotifierProvider<AppModel>.value(
      key: ValueKey('pathwise-model-${session.generation}'),
      value: session.model,
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectivityService>.value(
            value: session.connectivity,
          ),
          ChangeNotifierProvider<CloudSyncService>.value(value: session.cloud),
        ],
        child: PathwiseApp(
          key: ValueKey('pathwise-app-${session.generation}'),
          clock: widget.clock,
          offerLevelOneDemo: true,
          connectivity: session.connectivity,
        ),
      ),
    );
  }
}

class PathwiseStartup extends StatefulWidget {
  const PathwiseStartup({
    required this.theme,
    required this.initialize,
    this.clock,
    this.session,
    this.onReady,
    super.key,
  });

  final PathwiseTheme theme;
  final Future<AppModel> Function() initialize;
  final AttackClock? clock;

  /// Present in the running app. Absent in widget tests, which only check the
  /// startup transition.
  final AppSession? session;
  final VoidCallback? onReady;

  @override
  State<PathwiseStartup> createState() => _PathwiseStartupState();
}

class _PathwiseStartupState extends State<PathwiseStartup> {
  late Future<AppModel> _startup;
  bool _firstFrameReady = false;

  @override
  void initState() {
    super.initState();
    _startup = Future.sync(widget.initialize);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppModel>(
      future: _startup,
      builder: (context, snapshot) {
        final palette = BoardPalette.palettes[widget.theme]!;
        final model = snapshot.data;
        if (model == null && !snapshot.hasError) return const SizedBox.shrink();
        if (!_firstFrameReady) {
          _firstFrameReady = true;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => widget.onReady?.call(),
          );
        }
        return model != null
            ? widget.session != null
                  ? PathwiseRoot(
                      key: const ValueKey('pathwise-app'),
                      session: widget.session!,
                      clock: widget.clock,
                    )
                  : ChangeNotifierProvider(
                      key: const ValueKey('pathwise-app'),
                      create: (_) => model,
                      child: PathwiseApp(
                        clock: widget.clock,
                        offerLevelOneDemo: true,
                      ),
                    )
            : MaterialApp(
                key: const ValueKey('pathwise-loading'),
                title: 'Pathwise',
                debugShowCheckedModeBanner: false,
                scrollBehavior: const PathwiseScrollBehavior(),
                theme: palette.theme,
                home: Scaffold(
                  backgroundColor: palette.canvas,
                  body: GameStatePanel.error(
                    title: 'Pathwise couldn’t open',
                    message: 'Try opening the game again.',
                    onAction: () => setState(() {
                      _startup = widget.initialize();
                    }),
                  ),
                ),
              );
      },
    );
  }
}

class PathwiseApp extends StatefulWidget {
  const PathwiseApp({
    this.clock,
    this.offerLevelOneDemo = false,
    this.connectivity,
    super.key,
  });
  final bool offerLevelOneDemo;
  final AttackClock? clock;

  /// Absent in widget tests. Production always supplies it, which enables the
  /// internet requirement.
  final ConnectivityService? connectivity;

  @override
  State<PathwiseApp> createState() => _PathwiseAppState();
}

class _PathwiseAppState extends State<PathwiseApp> with WidgetsBindingObserver {
  Timer? _dayCheck;
  late final AppModel _model;
  late final BillingService _billing;
  late final AdService _ads;
  late final AchievementSync _achievements;
  late final NotificationService _notifications;
  Timer? _notificationSyncTimer;
  bool _syncingNotifications = false;
  bool _notificationSyncPending = false;
  final _navigator = GlobalKey<NavigatorState>();
  String? _lastDay;

  @override
  void initState() {
    super.initState();
    _model = context.read<AppModel>();
    _notifications = NotificationService();
    _notifications.attachTapHandler(_handleNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_requestNotificationPermissionOnce()),
    );
    _model.addListener(_scheduleNotificationSync);
    final connectivity = widget.connectivity;
    _achievements = AchievementSync(
      _model,
      isConnected: connectivity == null ? null : () => connectivity.online,
    );
    _ads = AdService(
      reserveInterstitial: _model.reserveAutomaticAd,
      onAdPlayingChanged: _model.setAdPlaying,
      isConnected: connectivity == null ? null : () => connectivity.online,
    );
    _syncAdEntitlements();
    _model.addListener(_syncAdEntitlements);
    connectivity?.addListener(_ads.connectivityChanged);
    unawaited(_model.sound.preload());
    final cloud = context.read<CloudSyncService?>();
    _billing = BillingService(
      canPurchase: connectivity == null ? null : () => connectivity.online,
      persist: (grant) => _model.applyVerifiedProduct(grant.id, grant.product),
      readyForConsumable: cloud == null
          ? null
          : () => cloud.prepareForPurchase(),
      beforeConsume: cloud == null
          ? null
          : () async {
              await cloud.syncNow();
            },
      onOwnedProducts: _model.reconcileOwnedProducts,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _model.refreshAttackClock();
        _achievements.foreground(true);
        unawaited(_billing.start());
        unawaited(_syncNotificationsNow());
      }
    });
    WidgetsBinding.instance.addObserver(this);
    _watchDate();
  }

  void _watchDate() {
    _dayCheck?.cancel();
    _checkDay();
    _dayCheck = Timer.periodic(const Duration(seconds: 15), (_) => _checkDay());
  }

  void _checkDay() {
    final day = _model.daily.key;
    if (_lastDay != null && _lastDay != day) _model.refreshDate();
    _lastDay = day;
  }

  void _syncAdEntitlements() => _ads.setAdFree(_model.adFree);

  void _scheduleNotificationSync() {
    _notificationSyncTimer?.cancel();
    _notificationSyncTimer = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_syncNotificationsNow()),
    );
  }

  Future<void> _requestNotificationPermissionOnce() async {
    if (!mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_model.notificationPreferences.enabled ||
          (prefs.getBool('notif_permission_prompted_v1') ?? false))
        return;
      await prefs.setBool('notif_permission_prompted_v1', true);
      if (!mounted) return;
      final alreadyGranted = await _notifications.refreshPermission();
      if (alreadyGranted || !mounted) return;
      final granted = await _notifications.requestPermission();
      if (granted && mounted) {
        unawaited(_syncNotificationsNow());
      }
    } catch (_) {
      // Ignore in widget tests where platform channels are not registered.
    }
  }

  Future<void> _syncNotificationsNow() async {
    if (!mounted) return;
    if (_syncingNotifications) {
      _notificationSyncPending = true;
      return;
    }
    _syncingNotifications = true;
    try {
      await _reconcileNotifications();
    } finally {
      _syncingNotifications = false;
      if (mounted && _notificationSyncPending) {
        _notificationSyncPending = false;
        _scheduleNotificationSync();
      }
    }
  }

  Future<void> _reconcileNotifications() async {
    final now = DateTime.now();
    final wheelWait = _model.fortuneWait;
    final boostClock = _model.progressionTime;
    final boostRemaining = Boost.values
        .map((boost) => _model.progression.remaining(boost, boostClock))
        .where((remaining) => remaining > 0)
        .firstOrNull;
    final installedThrough = _model.installedCampaignThrough;
    ({DateTime observed, int puzzles})? content;
    if (installedThrough > 0) {
      try {
        final prefs = await SharedPreferences.getInstance();
        const levelKey = 'notifications_verified_catalogue_level';
        const observedKey = 'notifications_verified_catalogue_observed';
        const countKey = 'notifications_verified_catalogue_count';
        final previous = prefs.getInt(levelKey) ?? installedThrough;
        if (installedThrough > previous) {
          await prefs.setInt(observedKey, now.millisecondsSinceEpoch);
          await prefs.setInt(countKey, installedThrough - previous);
        }
        if (prefs.getInt(levelKey) != installedThrough) {
          await prefs.setInt(levelKey, installedThrough);
        }
        final observed = prefs.getInt(observedKey);
        final count = prefs.getInt(countKey);
        if (observed != null && count != null) {
          content = (
            observed: DateTime.fromMillisecondsSinceEpoch(observed),
            puzzles: count,
          );
        }
      } catch (_) {
        // The reminder is optional when local preferences are unavailable.
      }
    }
    if (!mounted) return;
    final yesterday = dayKey(
      DateTime.parse('${_model.todayKey}T00:00:00Z')
          .subtract(const Duration(days: 1)),
    );
    await _notifications.syncSchedule(
      content: content,
      freezeUsed: _model.streak.days[yesterday] == 'protected',
      streakMilestone:
          _model.streakQualifiedToday &&
          const {7, 14, 30, 50, 100, 365}.contains(_model.streak.count),
      wheelReadyAt: wheelWait > 0
          ? now.add(Duration(milliseconds: wheelWait))
          : null,
      boostEndsAt: boostRemaining == null
          ? null
          : now.add(Duration(milliseconds: boostRemaining)),
      streakRecoverable: _model.dailyRecoveryDate != null,
      prefs: _model.notificationPreferences,
      dailySolvedToday: _model.dailySolvedToday,
      currentStreak: _model.streak.count,
      streakQualifiedToday: _model.streakQualifiedToday,
      streakProtectedToday: _model.streakProtectedToday,
      inGameplay: _model.activeId != null && !_model.complete,
    );
  }

  void _handleNotificationTap(NotificationCategory category) {
    if (!mounted) return;
    // Never interrupt an active puzzle.
    if (_model.activeId != null && !_model.complete) return;
    final ctx = _navigator.currentContext;
    if (ctx == null) return;
    switch (category) {
      case NotificationCategory.daily:
        final todayId = PuzzleId.daily(
          _model.dailyRecoveryDate ?? _model.todayKey,
        );
        unawaited(openPuzzle(ctx, todayId));
      case NotificationCategory.streak:
        unawaited(
          _navigator.currentState?.push<void>(
                MaterialPageRoute(builder: (_) => const StreakView()),
              ) ??
              Future.value(),
        );
      case NotificationCategory.wheel:
      case NotificationCategory.boost:
        unawaited(
          _navigator.currentState!.push<void>(
            MaterialPageRoute(
              builder: (_) => category == NotificationCategory.wheel
                  ? const FortuneView()
                  : const ProgressionView(boosts: true),
            ),
          ),
        );
      case NotificationCategory.content:
        unawaited(
          _navigator.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => const CampaignJourneyView()),
          ),
        );
      case NotificationCategory.invite:
        unawaited(openPuzzle(ctx, PuzzleId.level(_model.highestUnlocked)));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    _ads.setForeground(active);
    _achievements.foreground(active);
    if (active) {
      _watchDate();
      unawaited(_refreshAttackClock());
      unawaited(_syncNotificationsNow());
    } else {
      _model.setForeground(false);
      _dayCheck?.cancel();
      unawaited(_syncNotificationsNow());
    }
  }

  Future<void> _refreshAttackClock() async {
    await widget.clock?.sync();
    if (mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _model.refreshAttackClock();
      _model.setForeground(true);
    }
  }

  @override
  void dispose() {
    _dayCheck?.cancel();
    _notificationSyncTimer?.cancel();
    _model.removeListener(_syncAdEntitlements);
    _model.removeListener(_scheduleNotificationSync);
    WidgetsBinding.instance.removeObserver(this);
    _billing.dispose();
    widget.connectivity?.removeListener(_ads.connectivityChanged);
    _ads.dispose();
    _achievements.dispose();
    _notifications.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.select((AppModel model) => model.theme);
    final connectivity = widget.connectivity;
    final cloud = context.read<CloudSyncService?>();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _billing),
        ChangeNotifierProvider.value(value: _ads),
        ChangeNotifierProvider.value(value: _achievements),
        ChangeNotifierProvider.value(value: _notifications),
      ],
      child: MaterialApp(
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        scrollBehavior: const PathwiseScrollBehavior(),
        title: 'Pathwise',
        theme: BoardPalette.palettes[theme]!.theme,
        // A theme change is a single palette swap. Interpolating every color
        // can expose mismatched foregrounds and surfaces as a brief flash.
        themeAnimationDuration: Duration.zero,
        builder: (context, child) {
          final page = connectivity == null
              ? child!
              : CloudChoiceWatcher(
                  navigatorKey: _navigator,
                  cloud: cloud,
                  child: ConnectionGate(
                    connectivity: connectivity,
                    child: child,
                  ),
                );
          // Keep the navigator, dialogs and pointer coordinates in the same
          // usable pane on devices with a separating hinge.
          return DisplayFeatureSubScreen(
            child: LayoutBuilder(
              builder: (context, bounds) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: bounds.biggest),
                child: page,
              ),
            ),
          );
        },
        home: MainMenuView(
          offerPendingFortune: widget.clock != null,
          offerLevelOneDemo: widget.offerLevelOneDemo,
        ),
      ),
    );
  }
}
