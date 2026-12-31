import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../catalogue/repository.dart';
import '../catalogue/sync.dart';
import '../logic/achievement_sync.dart';
import '../logic/connectivity_service.dart';
import '../logic/engine/spec.dart';
import '../logic/game_controller.dart';
import '../logic/game_state_storage.dart';
import '../logic/haptic_service.dart';
import '../logic/level_one.dart';
import '../logic/mechanic_tutorials.dart';
import '../logic/puzzle.dart';
import '../logic/puzzle_random.dart';
import '../logic/puzzle_service.dart';
import '../logic/sound_service.dart';
import '../logic/star_rating.dart';
import '../persistence/save_pages.dart';
import 'campaign_history.dart';
import 'economy.dart';
import 'economy_activity.dart';
import 'entitlements.dart';
import 'fortune.dart';
import 'game_state.dart';
import 'journey.dart';
import 'native_achievements.dart';
import 'notification_preferences.dart';
import 'play_streak.dart';
import 'product_catalog.dart';
import 'progression.dart';
import 'theme_mastery.dart';
import 'time_attack.dart';
import 'user_preferences.dart';

/// Replaces board generation in tests.
typedef PuzzleLoader = Future<VerifiedPuzzle> Function(PuzzleSpec spec);

class AppModel extends ChangeNotifier
    implements BoardControls, RejectionControls, AchievementSyncTarget {
  final Future<bool> Function(int minutes, int score)? submitAttack;
  AppModel({
    this.submitAttack,
    required this.storage,
    required Map<String, dynamic> snapshot,
    DateTime Function()? today,
    PuzzleLoader? loader,
    PuzzleService? puzzles,
    CampaignCatalogue? catalogue,
    CatalogueSync? catalogueSync,
    BootTime? Function()? bootTime,
    this.debugTools = false,
    Set<Capability> debugPremium = const {},
    this.saveDebugPremium,
    this.debugLevelAccess = false,
    this.connectivity,
    this.onPersisted,
    SoundService? sound,
    HapticService? haptic,
  }) : _wallClock = today ?? DateTime.now,
       _loader = loader,
       _catalogue = catalogue,
       _catalogueSync = catalogueSync,
       _puzzles = puzzles ?? PuzzleService(),
       _bootTime = bootTime ?? (() => null),
       _prefs = UserPreferences.fromJson(_map(snapshot['preferences'])),
       _providedSound = sound,
       _providedHaptic = haptic {
    if (developerMode) _debugPremium = Set.of(debugPremium);
    _levelOneDemoSeen = snapshot['levelOneDemoSeen'] is bool
        ? snapshot['levelOneDemoSeen'] as bool
        : snapshot.isNotEmpty;
    _tutorialStatus.addAll(
      _map(snapshot['mechanicTutorials'])
          .map((key, value) => MapEntry(key, value.toString())),
    );
    _freezeSerial = snapshot['freezeSerial'] as int? ?? 0;
    streak = PlayStreak(_map(snapshot['playStreak']));
    _achievements = AchievementLedger(_map(snapshot['nativeAchievements']));
    activity = EconomyActivity(_map(snapshot['economyActivity']));
    final singleDaily = snapshot['dailyFormat'] == 1;
    _attempts.addAll(_map(snapshot['attempts']));
    // Legacy paths refer to different boards. Keep all earned state.
    if (!singleDaily) {
      _attempts.removeWhere(
        (key, _) =>
            key.startsWith('daily/') || key.startsWith('daily-checkpoint/'),
      );
    }
    _legacyDaily.addAll(_map(snapshot['legacyDaily']));
    _paged = snapshot['schemaVersion'] == pagedSchema;
    if (_paged) _campaign.load(snapshot);
    for (final entry in _map(snapshot['results']).entries) {
      final data = _map(entry.value);
      final time = data['milliseconds'];
      final hints = data['hints'];
      if (time is int && time >= 0 && hints is int && hints >= 0) {
        final run = (
          milliseconds: time,
          hints: hints,
          unassisted: data['unassisted'] == true || hints == 0,
        );
        final savedStars = data['stars'];
        final level = _levelFromKey(entry.key);
        if (level != null && level > 0) {
          if (snapshot['schemaVersion'] == pagedSchema)
            throw const FormatException('Mixed campaign formats');
          _putLevel(
            level,
            run,
            savedStars is int && savedStars >= 0 && savedStars <= 3
                ? savedStars
                : 0,
          );
        } else {
          _results[entry.key] = run;
          if (entry.key.startsWith('daily/') &&
              (!singleDaily || data['legacy'] == true)) {
            _legacyOnly.add(entry.key);
          }
        }
      }
    }
    if (singleDaily &&
        snapshot['rankedDay'] == todayKey &&
        snapshot['rankedTime'] is int) {
      _rankedDay = todayKey;
      _rankedTime = snapshot['rankedTime'] as int;
    }
    streak.reconcile(todayKey);
    final attackMinutes = snapshot['attackMinutes'];
    if (attackMinutes == 1 || attackMinutes == 3 || attackMinutes == 5) {
      _attackMinutes = attackMinutes as int;
    }
    final fortune = _map(snapshot['fortune']);
    if (fortune['boot'] is int && fortune['at'] is int) {
      _lastFreeFortune = (
        boot: fortune['boot'] as int,
        milliseconds: fortune['at'] as int,
      );
    }
    final pending = _map(fortune['pending']);
    if (pending
        case {
          'id': final String id,
          'prize': final String prize,
          'coins': final int coins,
        }
        when id.startsWith('wheel/') && coins > 0 && coins <= 160) {
      _pendingFortune = (
        id: id,
        prize: FortunePrize(prize, '$coins coins', 0, coins),
      );
    }
    progression = Progression(_map(snapshot['progression']));
    if (snapshot['progressionBoot'] != _bootTime()?.boot) {
      progression.active.clear();
    } else {
      progression.sanitizeActive(
        _bootTime()?.milliseconds ?? _wallClock().millisecondsSinceEpoch,
      );
    }
    final savedHints = snapshot['hintBalance'];
    _hintBalance = savedHints is int
        ? max(0, savedHints)
        : snapshot.isEmpty
        ? economy.starterHints
        : 0;
    _hintEvents.addAll(
      (snapshot['hintEvents'] as List? ?? []).whereType<String>(),
    );
    for (final event in _map(snapshot['hintAdDays']).entries) {
      if (event.value is String) _hintAdDays[event.key] = event.value as String;
    }
    for (final event in _map(snapshot['boostAdDays']).entries) {
      if (event.value is String)
        _boostAdDays[event.key] = event.value as String;
    }
    _hintPurchaseSerial = snapshot['hintPurchaseSerial'] as int? ?? 0;
    final journey = _map(snapshot['journey']);
    final chests = journey['chapterChests'];
    if (_paged) _chapterChests.restore(journey['chapterChestsBits']);
    if (chests is List) {
      _chapterChests.addAll(
        chests.whereType<int>().where((chapter) => chapter >= 0),
      );
    }
    _journeyClears = max(
      0,
      journey['clears'] is int ? journey['clears'] as int : 0,
    );
    final claimedMysteries = journey['claimedMysteries'];
    if (_paged) _claimedMysteries.restore(journey['claimedMysteriesBits']);
    if (claimedMysteries is List) {
      _claimedMysteries.addAll(claimedMysteries.whereType<int>());
    }
    final upcoming = journey['upcoming'];
    if (upcoming is String && _isValidMysteryItem(upcoming)) {
      _upcomingDiscoveryItem = upcoming;
    }
    final adStamp = _map(snapshot['lastAutomaticAd']);
    if (adStamp['boot'] is int && adStamp['milliseconds'] is int) {
      _lastAutomaticAd = (
        boot: adStamp['boot'] as int,
        milliseconds: adStamp['milliseconds'] as int,
      );
    }
    if (snapshot['attack'] case final Map data)
      attack = AttackRun.fromJson(data);
    if (snapshot['attackHistory'] case final List entries) {
      attackHistory.addAll(entries.whereType<Map>().map(AttackRun.fromJson));
    }
    _wallet = Wallet(
      snapshot['ledger'] ?? (snapshot.isEmpty ? null : <Object>[]),
      _today(),
      archivedCoins: snapshot['archivedCoins'] as int? ?? 0,
    );
    if (snapshot['schemaVersion'] == pagedSchema) {
      _wallet.archive.load(pagesOf(snapshot), _map(snapshot['activePages']));
    }
    // Offers and their claim markers travel in the same economy snapshot.
    final crateData = _map(snapshot['pendingCrate']);
    if (crateData case {
      'id': final String id,
      'hints': final bool hints,
      'free': final int free,
      'enhanced': final int enhanced,
    }) {
      if (id.startsWith('crate/') &&
          !_alreadyPaid(id) &&
          free > 0 &&
          enhanced > free) {
        _pendingCrate = (
          id: id,
          reward: (hints: hints, free: free, enhanced: enhanced),
        );
      }
    }
    for (final entry in _map(journey['pending']).entries) {
      final cycle = int.tryParse(entry.key);
      final item = entry.value;
      if (cycle != null &&
          cycle > 0 &&
          cycle <= _journeyClears ~/ discoveryInterval &&
          !_claimedMysteries.contains(cycle) &&
          !_alreadyPaid('journey/mystery/$cycle') &&
          item is String &&
          _isValidMysteryItem(item)) {
        _pendingDiscoveries[cycle] = item;
      }
    }
    for (final event in _map(snapshot['coinAdDays']).entries) {
      if (event.value is String) _coinAdDays[event.key] = event.value as String;
    }
    for (final date in [
      ..._coinAdDays.values,
      ..._hintAdDays.values,
      ..._boostAdDays.values,
    ]) {
      _markRewardDay(date);
    }
    _owned.addAll(
      PathwiseTheme.values.where((theme) => economy.themePrice(theme) == 0),
    );
    final owned = snapshot['ownedThemes'];
    if (owned is List) {
      _owned.addAll(
        PathwiseTheme.values.where((theme) => owned.contains(theme.name)),
      );
    }
    for (final (key, product) in _permanentKeys) {
      if (snapshot[key] == true) _permanent.add(product);
    }
    final tips = snapshot['ownedTips'];
    if (tips is List)
      _ownedTips.addAll(tips.map(PathTip.fromId).whereType<PathTip>());
    // A durable debit is also proof of ownership if an older or damaged
    // snapshot is missing the cosmetic list; never charge the same ID twice.
    for (final tip in PathTip.values) {
      if (_wallet.contains('tip/${tip.name}')) _ownedTips.add(tip);
    }
    final savedTip = PathTip.fromId(snapshot['equippedTip']);
    if (savedTip != null && ownsTip(savedTip)) _equippedTip = savedTip;
    if (!ownsTheme(_prefs.theme)) _prefs.theme = PathwiseTheme.field;
    final savedTime = snapshot['playMilliseconds'];
    _playMilliseconds = savedTime is int && savedTime >= 0
        ? savedTime
        : _results.values.fold(
            _campaign.elapsed,
            (sum, run) => sum + run.milliseconds,
          );
    _highestUnlocked = _campaign.highest + 1;
    _levelsSolved = _campaign.count;
    _zeroStarClears = _campaign.ratings[0];
    _oneStarClears = _campaign.ratings[1];
    _twoStarClears = _campaign.ratings[2];
    _threeStarClears = _campaign.ratings[3];
    _campaignStars = _oneStarClears + 2 * _twoStarClears + 3 * _threeStarClears;
    final savedUnlocked = snapshot['highestUnlocked'];
    if (savedUnlocked is int)
      _highestUnlocked = max(_highestUnlocked, savedUnlocked);
    _updateLongestStreak();
    this.haptic = _providedHaptic ?? HapticService(enabled: _prefs.haptics);
    this.haptic.enabled = _prefs.haptics;
    this.sound =
        _providedSound ??
        SoundService(enabled: _prefs.soundEnabled, volume: _prefs.soundVolume);
    this.sound.enabled = _prefs.soundEnabled;
    this.sound.volume = _prefs.soundVolume;
    connectivity?.addListener(_onConnectivityChanged);
    _syncSubscription = _catalogueSync?.statuses.listen(_onCatalogueStatus);
  }

  final SoundService? _providedSound;
  final HapticService? _providedHaptic;

  /// Null in unit tests that exercise rules without a network check.
  final ConnectivityService? connectivity;

  /// Receives every snapshot written to the device save, for cloud sync.
  final void Function(Map<String, dynamic> snapshot)? onPersisted;

  /// Whether network-dependent services (ads, billing, cloud sync) have
  /// connectivity. Core gameplay and local economy operate offline-first.
  bool get onlineReady => connectivity == null || connectivity!.online;

  void _onConnectivityChanged() {
    if (_disposed) return;
    if (connectivity?.online ?? false) {
      unawaited(_catalogueSync?.connectivityChanged(online: true));
    }
    _syncClock();
    _processCrates();
    notifyListeners();
  }

  final BootTime? Function() _bootTime;

  /// The Store category the player last used, so reopening the Store resumes
  /// there. Session-only: it is never saved.
  int lastStoreCategory = 0;
  BootTime? _lastAutomaticAd;
  Future<bool> reserveAutomaticAd() async {
    if (adFree || storageError || !_foreground) return false;
    final now = _bootTime();
    if (now == null) return false;
    final last = _lastAutomaticAd;
    if (last != null) {
      final elapsed = last.boot == now.boot
          ? now.milliseconds - last.milliseconds
          : now.milliseconds;
      if (elapsed < EconomyRules.automaticAdGap.inMilliseconds) return false;
    }
    _lastAutomaticAd = now;
    return flush();
  }

  final _hintAdDays = <String, String>{};
  final _hintEvents = <String>{};
  AttackRun? attack;
  final attackHistory = <AttackRun>[];
  final attackRemaining = ValueNotifier(AttackRun.duration);
  Timer? _attackTicker;
  int get attackBest =>
      attackHistory.fold(0, (best, run) => max(best, run.score));
  int get attackHighest =>
      attackHistory.fold(0, (best, run) => max(best, run.clears.length));

  bool _openingAttack = false;
  int _attackMinutes = 3;
  int get attackMinutes => _attackMinutes;

  void selectAttackMinutes(int minutes) {
    if (![1, 3, 5].contains(minutes) || minutes == _attackMinutes) return;
    _attackMinutes = minutes;
    notifyListeners();
    unawaited(flush());
  }

  int attackBestFor(int minutes) => attackHistory
      .where((run) => run.minutes == minutes)
      .fold(0, (best, run) => max(best, run.score));

  void stopAttack() {
    final run = attack;
    if (run == null || run.finished) return;
    if (activeId?.mode == PlayMode.attack) close();
    attack = null;
    _attackTicker?.cancel();
    _attackTicker = null;
    final prefix = 'attack/${run.id}/';
    _attempts.removeWhere((key, _) => key.startsWith(prefix));
    attackRemaining.value = Duration.zero;
    unawaited(flush());
    notifyListeners();
  }

  Future<bool> restartAttack() async {
    stopAttack();
    return openAttack();
  }

  Future<bool> openAttack() async {
    if (_openingAttack || _disposed) return false;
    _openingAttack = true;
    try {
      return await _openAttack();
    } finally {
      _openingAttack = false;
    }
  }

  Future<bool> _openAttack() async {
    final now = _bootTime();
    if (now == null || storageError) return false;
    refreshAttackClock();
    if (attack == null || attack!.finished) {
      final next = AttackRun(
        'v2-${now.boot}-${now.milliseconds}-${Random.secure().nextInt(1 << 32)}',
        now.boot,
        now.milliseconds + Duration(minutes: _attackMinutes).inMilliseconds,
        now.milliseconds,
        attackBestFor(_attackMinutes),
        minutes: _attackMinutes,
      );
      attack = next;
      if (!await flush()) {
        if (identical(attack, next)) attack = null;
        return false;
      }
    }
    if (_disposed) return false;
    final run = attack!;
    refreshAttackClock();
    await open(PuzzleId.attack('${run.id}/${run.clears.length}'));
    return true;
  }

  void refreshAttackClock() {
    final run = attack;
    final now = _bootTime();
    if (run == null || now == null || run.finished) return;
    final remaining = run.remaining(now);
    attackRemaining.value = Duration(milliseconds: remaining);
    if (remaining == 0) {
      final previous = achievementCounters;
      run.finished = true;
      _attackTicker?.cancel();
      _attackTicker = null;
      final reward = economy.attackReward(
        run.clears.length,
        chapter: chapterFor(highestUnlocked),
      );
      if (_wallet.add(
        'attack/${run.id}',
        'Time Attack reward',
        reward,
        _today(),
      )) {
        run.coins = reward;
      }
      attackHistory.add(run);
      if (run.canRank) unawaited(submitAttack?.call(run.minutes, run.score));
      _celebrateAchievements(previous);
      final beforeAchievements = coinBalance;
      _awardAchievements();
      run.coins += coinBalance - beforeAchievements;
      feedback(HapticEvent.attackFinished, SoundEvent.attackFinished);
      if (activeId?.mode == PlayMode.attack) {
        final key = activeId!.key;
        _attempts.remove(key);
        _game?.end();
        _syncClock();
      }
      unawaited(flush());
      notifyListeners();
    } else {
      _attackTicker ??= Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => refreshAttackClock(),
      );
    }
  }

  late final Progression progression;
  int get progressionTime =>
      _bootTime()?.milliseconds ?? _wallClock().millisecondsSinceEpoch;
  Timer? _crateTimer;
  BootTime? _crateAnchor;
  int _unsavedCrateTime = 0;
  Crate? _pendingCrate;
  Crate? _fallingCrate;
  bool _retryCrate = false;
  bool _crateRevealed = false;
  Crate? get fallingCrate => _fallingCrate;
  int get hintsRemaining => _hintBalance;

  bool _savingProgression = false;

  Future<bool> _saveProgressionMutation(bool Function() mutate) async {
    if (_savingProgression || _disposed || storageError) return false;
    _savingProgression = true;
    final walletBefore = _wallet.snapshot();
    final revisionBefore = achievementRevision;
    final serialBefore = progression.serial;
    final mapsBefore = [
      for (final map in [
        progression.themeRanks,
        progression.themeStyles,
        progression.ranks,
        progression.inventory,
        progression.active,
        activity.counts,
        activity.balances,
      ])
        (map, Map<String, int>.of(map)),
    ];
    try {
      if (!mutate()) return false;
      if (!await flush()) {
        _wallet.restore(walletBefore);
        achievementRevision = revisionBefore;
        progression.serial = serialBefore;
        for (final (map, before) in mapsBefore) {
          map
            ..clear()
            ..addAll(before);
        }
        if (!_disposed) notifyListeners();
        return false;
      }
      if (!_disposed) {
        feedback(HapticEvent.research, SoundEvent.research);
        notifyListeners();
      }
      return true;
    } finally {
      _savingProgression = false;
    }
  }

  int researchClearsLeft(Research item) => item.remainingClears(
    progression.rank(item),
    highestUnlocked - 1,
    qualifyingDailies,
  );

  Future<bool> research(Research item) => _saveProgressionMutation(() {
    final rank = progression.rank(item);
    if (rank >= item.limit ||
        !progression.unlocked(item) ||
        researchClearsLeft(item) > 0 ||
        !_wallet.add(
          'research/${item.name}/$rank',
          item.title,
          -item.price(rank),
          _today(),
        ))
      return false;
    progression.ranks[item.name] = rank + 1;
    achievementRevision++;
    activity.event(EconomyEvent.researchBought, coinBalance);
    _awardAchievements();
    return true;
  });

  final _boostAdDays = <String, String>{};

  int boostAdsToday(Boost item) => _boostAdDays.entries
      .where(
        (entry) =>
            entry.key.startsWith('${item.name}/') && entry.value == _localDay,
      )
      .length;

  bool canEarnBoostAd(Boost item) =>
      !_disposed &&
      !storageError &&
      _rewardDayAvailable &&
      (item == Boost.doubleTen ||
          (item == Boost.tripleFifteen &&
              adsToday >= economy.coinAdMilestone &&
              boostAdsToday(item) == 0));

  Future<bool> grantBoostAd(Boost item, String event) async {
    if (!onlineReady) return false;
    if (!canEarnBoostAd(item) || !_hintEvents.add(event)) return false;
    final key = '${item.name}/$event';
    final prevDay = _boostAdDays[key];
    final prevLastDay = _lastRewardedDay;
    final prevCount = progression.inventory[item.name];
    _boostAdDays[key] = _localDay;
    _markRewardDay(_localDay);
    progression.inventory.update(
      item.name,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
    if (!await flush()) {
      _hintEvents.remove(event);
      if (prevDay == null) {
        _boostAdDays.remove(key);
      } else {
        _boostAdDays[key] = prevDay;
      }
      _lastRewardedDay = prevLastDay;
      if (prevCount == null) {
        progression.inventory.remove(item.name);
      } else {
        progression.inventory[item.name] = prevCount;
      }
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  Future<bool> buyBoost(Boost item) => _saveProgressionMutation(() {
    if (!_wallet.add(
      'boost/${progression.serial}',
      item.title,
      -progression.discount(item.price),
      _today(),
    ))
      return false;
    progression.serial++;
    activity.event(EconomyEvent.boostBought, coinBalance);
    progression.inventory.update(
      item.name,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    return true;
  });

  Future<bool> activateBoost(Boost item) => _saveProgressionMutation(() {
    final now = progressionTime;
    if (!progression.canActivate(item, now)) return false;
    progression.activate(item, now);
    return true;
  });

  /// Ends an active boost immediately. The consumed boost is not refunded.
  Future<bool> stopBoost(Boost item) => _saveProgressionMutation(() {
    if (progression.remaining(item, progressionTime) <= 0) return false;
    progression.active.remove(item.name);
    return true;
  });

  void setDebugResources({int? coins, int? hints}) {
    if (!developerMode || storageError) return;
    if (coins != null && coins >= 0) {
      _wallet.add(
        'debug/${progression.serial++}',
        'Developer adjustment',
        coins - coinBalance,
        _today(),
      );
    }
    if (hints != null && hints >= 0) _hintBalance = hints;
    _progressionChanged();
  }

  void forceCrateForDebug() {
    if (!kDebugMode ||
        !_inPlay ||
        _game == null ||
        complete ||
        activeId?.mode == PlayMode.attack ||
        _fallingCrate != null) {
      return;
    }
    _fallingCrate = _pendingCrate ??= (
      id: 'crate/debug/${progression.serial++}',
      reward: coinChoice(45),
    );
    unawaited(flush());
    notifyListeners();
  }

  bool revealCrate(Crate crate) {
    if (_fallingCrate != crate ||
        _crateRevealed ||
        isDrawing ||
        !_foreground ||
        storageError)
      return false;
    _crateRevealed = true;
    _processCrates();
    return true;
  }

  void dismissCrate(Crate crate) {
    if (_fallingCrate != crate) return;
    // Retry this same prize after its cooldown or on the next board.
    _retryCrate = true;
    _fallingCrate = null;
    _crateRevealed = false;
    if (!_disposed) {
      _processCrates();
      notifyListeners();
    }
  }

  bool _alreadyPaid(String id) =>
      _wallet.contains(id) || _hintEvents.contains(id);

  bool _validReceipt(String id) =>
      id.trim().isNotEmpty &&
      !_hintEvents.contains(id) &&
      !_wallet.contains('crate-ad/$id');

  Future<bool> claimFreeCrate(Crate crate) => _claimCrate(crate, null);

  Future<bool> Function(String)? crateRewardCallback(Crate crate) {
    if (!_crateRevealed || _pendingCrate != crate || storageError) return null;
    return (receipt) => _claimCrate(crate, receipt);
  }

  Future<bool> _claimCrate(Crate crate, String? receipt) async {
    while (_transactionWrite != null) {
      await _transactionWrite;
    }
    if (_disposed ||
        storageError ||
        _pendingCrate != crate ||
        (receipt == null && !_crateRevealed) ||
        _alreadyPaid(crate.id) ||
        (receipt != null && !_validReceipt(receipt)))
      return false;

    final wallet = _wallet.snapshot();
    final hints = _hintBalance;
    final previousCounts = Map.of(activity.counts);
    final previousBalances = Map.of(activity.balances);
    final legendary = progression.legendary;
    final revision = achievementRevision;
    final amount = receipt == null ? crate.reward.free : crate.reward.enhanced;
    if (crate.reward.hints) {
      _hintEvents.add(crate.id);
      _hintBalance += amount;
    } else if (!_wallet.add(crate.id, 'Supply crate', amount, _today())) {
      return false;
    }
    if (receipt != null) _hintEvents.add(receipt);
    _pendingCrate = null;
    activity.event(EconomyEvent.crateCollected, coinBalance);
    if (!crate.reward.hints && crate.reward.enhanced == crateTopPrize) {
      progression.legendary++;
      achievementRevision++;
    }
    _awardAchievements();
    final saved = await _persistTransaction(() {
      _wallet.restore(wallet);
      _hintBalance = hints;
      _hintEvents.remove(crate.id);
      if (receipt != null) _hintEvents.remove(receipt);
      progression.legendary = legendary;
      achievementRevision = revision;
      activity.counts
        ..clear()
        ..addAll(previousCounts);
      activity.balances
        ..clear()
        ..addAll(previousBalances);
      _pendingCrate = crate;
    });
    if (!saved) return false;
    if (_fallingCrate == crate) {
      _fallingCrate = null;
      _crateRevealed = false;
    }
    if (!_disposed) {
      _processCrates();
      feedback(HapticEvent.treasure, SoundEvent.treasure);
      notifyListeners();
    }
    return true;
  }

  void _progressionChanged() {
    feedback(HapticEvent.research, SoundEvent.research);
    unawaited(flush());
    notifyListeners();
  }

  void _processCrates({bool ending = false}) {
    final now = _bootTime();
    final previous = _crateAnchor;
    final eligible =
        now != null &&
        _foreground &&
        _inPlay &&
        _started &&
        _game != null &&
        activeId?.mode != PlayMode.attack &&
        !complete &&
        !storageError &&
        !ending &&
        !_crateRevealed;
    _crateAnchor = eligible ? now : null;
    if (eligible) {
      _crateTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => _processCrates(),
      );
    } else {
      _crateTimer?.cancel();
      _crateTimer = null;
    }
    if (previous != null && now != null && previous.boot == now.boot) {
      final before = progression.crateWait;
      progression.accrueCrateTime(now.milliseconds - previous.milliseconds);
      _unsavedCrateTime += before - progression.crateWait;
    }
    if (ending) {
      _retryCrate = false;
      _fallingCrate = null;
      _crateRevealed = false;
    }
    final ready =
        eligible &&
        _fallingCrate == null &&
        !isDrawing &&
        (!_retryCrate || progression.crateWait == 0) &&
        _transactionWrite == null;
    final crate = ready
        ? _pendingCrate ??
              progression.considerCrate(
                now,
                () =>
                    PuzzleRandom(puzzleSeed('crate/${progression.serial}'))
                        .nextInt(100),
              )
        : null;
    if (crate != null) {
      if (_retryCrate) progression.resetCrateWait();
      _retryCrate = false;
      _pendingCrate = _fallingCrate = crate;
      haptic.selection();
      unawaited(flush());
      notifyListeners();
    } else if (_unsavedCrateTime >= 10000 &&
        !isDrawing &&
        !complete &&
        !ending) {
      unawaited(flush());
    }
  }

  late int _hintBalance;
  int _hintPurchaseSerial = 0;
  bool get canEarnHintAd => !_disposed && !storageError && _rewardDayAvailable;

  Future<bool> buyHint() async {
    if (_disposed || storageError) return false;
    final walletSnap = _wallet.snapshot();
    if (!_wallet.add(
      'hint/purchase/$_hintPurchaseSerial',
      'Hint',
      -economy.hintPrice,
      _today(),
    ))
      return false;
    _hintPurchaseSerial++;
    _hintBalance++;
    if (!await flush()) {
      _wallet.restore(walletSnap);
      _hintPurchaseSerial--;
      _hintBalance--;
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  Future<bool> grantHintAd(String event) async {
    if (!onlineReady) return false;
    if (!canEarnHintAd || !_hintEvents.add(event)) return false;
    final prevDay = _hintAdDays[event];
    final prevLastDay = _lastRewardedDay;
    _hintAdDays[event] = _localDay;
    _markRewardDay(_localDay);
    _hintBalance++;
    if (!await flush()) {
      _hintEvents.remove(event);
      if (prevDay == null) {
        _hintAdDays.remove(event);
      } else {
        _hintAdDays[event] = prevDay;
      }
      _lastRewardedDay = prevLastDay;
      _hintBalance--;
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  final Map<String, String> _tutorialStatus = {};
  final List<MechanicTutorial> _pendingTutorials = [];
  List<MechanicTutorial> get pendingMechanicTutorials =>
      List.unmodifiable(_pendingTutorials);
  Set<String> get acknowledgedMechanics => _tutorialStatus.keys.toSet();

  Future<bool> acknowledgeMechanic(
    MechanicTutorial mechanic, {
    required bool skipped,
  }) async {
    if (!_pendingTutorials.contains(mechanic)) return false;
    final previous = _tutorialStatus[mechanic.id];
    _tutorialStatus[mechanic.id] = skipped ? 'skipped' : 'completed';
    if (!await flush()) {
      if (previous == null) {
        _tutorialStatus.remove(mechanic.id);
      } else {
        _tutorialStatus[mechanic.id] = previous;
      }
      return false;
    }
    _pendingTutorials.remove(mechanic);
    if (_pendingTutorials.isEmpty && _game != null && !complete) {
      _started = true;
    }
    _syncClock();
    notifyListeners();
    return true;
  }

  bool get _canPlay => _gameplayAllowed;

  bool get _gameplayAllowed {
    if (_pendingTutorials.isNotEmpty) return false;
    if (activeId?.mode != PlayMode.attack) return true;
    final now = _bootTime();
    return now != null && (attack?.remaining(now) ?? 0) > 0;
  }

  final bool debugTools;
  final bool debugLevelAccess;
  bool get developerMode => kDebugMode && debugTools;
  final GameStateStorage storage;
  final DateTime Function() _wallClock;
  int _debugDays = 0;
  DateTime _today() {
    final now = _wallClock();
    if (!developerMode || _debugDays == 0) return now;
    return now.add(Duration(days: _debugDays));
  }

  void advanceDebugDay() {
    if (!developerMode || storageError) return;
    _debugDays++;
    streak.reconcile(todayKey);
    _progressionChanged();
  }

  void grantDebugProgression() {
    if (!developerMode || storageError) return;
    for (final item in Research.values) {
      progression.ranks[item.name] = item.limit;
    }
    for (final boost in Boost.values) {
      progression.inventory[boost.name] =
          (progression.inventory[boost.name] ?? 0) + 1;
    }
    streak.freezes = economy.maxFreezes;
    _progressionChanged();
  }

  final PuzzleLoader? _loader;
  final PuzzleService _puzzles;

  /// Where campaign boards come from. Null generates them at run time, which
  /// only debug builds and tests do; Daily and Time Attack always generate.
  final CampaignCatalogue? _catalogue;
  final CatalogueSync? _catalogueSync;
  StreamSubscription<SyncStatus>? _syncSubscription;

  /// Set when the level being opened is not installed. The screen explains it
  /// and offers a retry; it never plays a different board.
  LevelUnavailable? levelUnavailable;

  /// What the background level download is doing, or null with no downloads.
  int get installedCampaignThrough => _catalogue?.installedThrough ?? 0;

  SyncStatus? get catalogueStatus => _catalogueSync?.status;

  /// Asks for the pack the player is waiting for. The level opens again by
  /// itself when the pack is installed.
  Future<void> retryUnavailable() async {
    final id = activeId;
    if (id == null) return;
    final sync = _catalogueSync;
    if (sync == null) {
      await open(id);
      return;
    }
    await sync.retry();
    if (!_disposed && activeId == id && levelUnavailable != null) {
      notifyListeners();
    }
  }

  void _onCatalogueStatus(SyncStatus status) {
    if (_disposed) return;
    final waiting = levelUnavailable;
    final id = activeId;
    if (waiting != null &&
        id != null &&
        id.mode == PlayMode.levels &&
        _catalogue?.availability(id.level) == LevelAvailability.available) {
      unawaited(open(id));
      return;
    }
    notifyListeners();
  }

  final UserPreferences _prefs;
  late final Wallet _wallet;
  final _owned = <PathwiseTheme>{};
  final _ownedTips = <PathTip>{PathTip.classic};
  PathTip _equippedTip = PathTip.classic;
  bool _cosmeticMutation = false;

  /// The equipped tip, or the starter when the equipped one is no longer
  /// accessible, for example after a refund removed Path Tips Forever.
  PathTip get equippedTip =>
      ownsTip(_equippedTip) ? _equippedTip : PathTip.classic;
  bool ownsTip(PathTip tip) => hasPathTipPass || _ownedTips.contains(tip);

  /// Coin debit, ownership and the equipped tip share one save.
  Future<bool> buyTip(PathTip tip) async {
    if (_cosmeticMutation ||
        _disposed ||
        storageError ||
        ownsTip(tip) ||
        tip.price <= 0)
      return false;
    _cosmeticMutation = true;
    final walletBefore = _wallet.snapshot();
    final equippedBefore = _equippedTip;
    try {
      if (!_wallet.add(
        'tip/${tip.name}',
        'Unlocked ${tip.label}',
        -tip.price,
        _today(),
      ))
        return false;
      _ownedTips.add(tip);
      _equippedTip = tip;
      if (!await flush()) {
        _wallet.restore(walletBefore);
        _ownedTips.remove(tip);
        _equippedTip = equippedBefore;
        if (!_disposed) notifyListeners();
        return false;
      }
      feedback(HapticEvent.cosmetic, SoundEvent.cosmetic);
      if (!_disposed) notifyListeners();
      return true;
    } finally {
      _cosmeticMutation = false;
    }
  }

  Future<bool> equipTip(PathTip tip) async {
    if (_cosmeticMutation || _disposed || storageError || !ownsTip(tip))
      return false;
    _cosmeticMutation = true;
    try {
      _equippedTip = tip;
      feedback(HapticEvent.cosmetic, SoundEvent.cosmetic);
      notifyListeners();
      return await flush();
    } finally {
      _cosmeticMutation = false;
    }
  }

  /// Permanent entitlement products the player owns (see
  /// `entitlements.dart`). Individually bought cosmetics live in `_owned` and
  /// `_ownedTips` and are never removed when a product here is revoked.
  final _permanent = <String>{};
  static const _permanentKeys = <(String, String)>[
    ('themePass', themePassProduct),
    ('removeAds', removeAdsProduct),
    ('premiumAllAccess', premiumProduct),
    ('pathTipsPass', pathTipsProduct),
    ('cosmeticsPass', cosmeticsProduct),
  ];

  /// The single resolution of what the player's purchases allow.
  Set<Capability> _debugPremium = {};
  final Future<void> Function(Set<Capability>)? saveDebugPremium;
  Set<Capability> get debugPremium => Set.unmodifiable(_debugPremium);
  bool _savingDebugPremium = false;

  Future<bool> setDebugPremium(Set<Capability> value) async {
    if (!developerMode || _savingDebugPremium) return false;
    _savingDebugPremium = true;
    try {
      final next = Set<Capability>.unmodifiable(value);
      await saveDebugPremium?.call(next);
      _debugPremium = next;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    } finally {
      _savingDebugPremium = false;
    }
  }

  Set<Capability> get capabilities => {
    ...effectiveCapabilities(_permanent),
    if (developerMode) ..._debugPremium,
  };
  Set<String> get ownedProducts => Set.unmodifiable(_permanent);
  bool get adFree => capabilities.contains(Capability.removeBannerAndExitAds);
  bool get premium => _permanent.contains(premiumProduct);
  int _highestUnlocked = 1;
  int _levelsSolved = 0;
  int _longestStreak = 0;
  int _campaignStars = 0;
  int _threeStarClears = 0;
  int _twoStarClears = 0;
  int _oneStarClears = 0;
  int _zeroStarClears = 0;

  void _recordCampaignStars({required int? oldStars, required int newStars}) {
    if (oldStars != null) {
      _campaignStars -= oldStars;
      switch (oldStars) {
        case 3:
          _threeStarClears--;
        case 2:
          _twoStarClears--;
        case 1:
          _oneStarClears--;
        default:
          _zeroStarClears--;
      }
    }
    _campaignStars += newStars;
    switch (newStars) {
      case 3:
        _threeStarClears++;
      case 2:
        _twoStarClears++;
      case 1:
        _oneStarClears++;
      default:
        _zeroStarClears++;
    }
  }

  int _playMilliseconds = 0;
  int _accountedMilliseconds = 0;
  final _chapterChests = JourneyIds();

  List<int> get pendingChapterChests => _chapterChests.toList()..sort();

  int chapterClears(int chapter) {
    var cleared = 0;
    for (
      var level = chapter * chapterSize + 1;
      level <= chapterEnd(chapter);
      level++
    ) {
      if (_campaign.has(level)) cleared++;
    }
    return cleared;
  }

  bool chapterClaimed(int chapter) =>
      _wallet.contains('journey/chapter/$chapter');

  bool chapterReady(int chapter) =>
      _chapterChests.contains(chapter) && !chapterClaimed(chapter);

  Future<bool> claimChapter(int chapter) async {
    if (_disposed || storageError || !chapterReady(chapter)) return false;
    final walletSnap = _wallet.snapshot();
    if (!_wallet.add(
      'journey/chapter/$chapter',
      'Chapter treasure',
      chapterRewardCoins(chapter),
      _today(),
    ))
      return false;
    _chapterChests.remove(chapter);
    _hintBalance += chapterRewardHints;
    if (!await flush()) {
      _wallet.restore(walletSnap);
      _chapterChests.add(chapter);
      _hintBalance -= chapterRewardHints;
      return false;
    }
    feedback(HapticEvent.treasure, SoundEvent.treasure);
    if (!_disposed) notifyListeners();
    return true;
  }

  int _journeyClears = 0;
  final _claimedMysteries = JourneyIds();
  final _pendingDiscoveries = <int, String>{};
  String? _upcomingDiscoveryItem;
  Discovery? latestDiscovery;
  bool latestDiscoveryClaimed = false;
  int? discoveryStartPercent;
  bool chapterCompletedThisVisit = false;
  bool firstCampaignClear = false;
  int completionCoins = 0;
  int attemptStars = 0;
  int previousAttemptBestStars = 0;
  int earnedStarCoins = 0;
  int? selectedMultiplier;

  int get completionBonusCoins => firstCampaignClear
      ? _wallet.amountOf('journey/multiplier/${activeId?.level}')
      : 0;

  int get discoveryPercent =>
      _journeyClears % discoveryInterval * 100 ~/ discoveryInterval;
  int get _currentMysteryCycle => (_journeyClears ~/ discoveryInterval) + 1;

  bool _isValidMysteryItem(String item) {
    if (item == Discovery.fallback || item == 'hints/3') return true;
    if (item.startsWith('coins/'))
      return (int.tryParse(item.substring(6)) ?? 0) > 10;
    if (item.startsWith('boost/')) {
      return Boost.values.any((b) => 'boost/${b.name}' == item);
    }
    if (item.startsWith('tip/')) {
      return PathTip.values.any((t) => 'tip/${t.name}' == item && t.price > 0);
    }
    if (item.startsWith('theme/')) {
      return PathwiseTheme.values.any(
        (th) => 'theme/${th.name}' == item && economy.themePrice(th) > 0,
      );
    }
    return false;
  }

  String _nextEligibleDiscoveryItem({required int cycle}) {
    final chosen = selectMysteryReward(
      cycle: cycle,
      ownedTips: _ownedTips,
      ownedThemes: _owned,
      hasThemePass: hasThemePass,
      hasTipPass: hasPathTipPass,
    );
    return chosen.item;
  }

  /// The persisted mystery reward for the current 10-puzzle cycle.
  /// Reconciles deterministically if a selected cosmetic was unlocked early.
  String get upcomingDiscoveryItem {
    final current = _upcomingDiscoveryItem;
    if (current != null &&
        _isValidMysteryItem(current) &&
        !_ownsDiscoveryItem(current)) {
      return current;
    }
    final next = _nextEligibleDiscoveryItem(cycle: _currentMysteryCycle);
    _upcomingDiscoveryItem = next;
    return next;
  }

  bool _ownsDiscoveryItem(String item) {
    if (item.startsWith('tip/')) {
      return PathTip.values.any(
        (tip) => 'tip/${tip.name}' == item && ownsTip(tip),
      );
    }
    if (item.startsWith('theme/')) {
      return PathwiseTheme.values.any(
        (theme) => 'theme/${theme.name}' == item && ownsTheme(theme),
      );
    }
    return false;
  }

  Discovery displayedDiscovery(Discovery discovery) =>
      _ownsDiscoveryItem(discovery.item)
      ? selectMysteryReward(
          cycle: discovery.number,
          ownedTips: _ownedTips,
          ownedThemes: _owned,
          hasThemePass: hasThemePass,
          hasTipPass: hasPathTipPass,
          salt: 97,
        )
      : discovery;

  void _advanceJourney(int level) {
    firstCampaignClear = true;
    discoveryStartPercent = discoveryPercent;
    final chapter = chapterFor(level);
    chapterCompletedThisVisit = chapterClears(chapter) == chapterSize;
    if (chapterCompletedThisVisit && !chapterClaimed(chapter)) {
      _chapterChests.add(chapter);
    }
    final selectedItem = upcomingDiscoveryItem;
    _journeyClears++;
    if (_journeyClears % discoveryInterval != 0) return;
    final cycle = _journeyClears ~/ discoveryInterval;
    final item =
        _isValidMysteryItem(selectedItem) && !_ownsDiscoveryItem(selectedItem)
        ? selectedItem
        : _nextEligibleDiscoveryItem(cycle: cycle);
    _pendingDiscoveries[cycle] = item;
    latestDiscovery = Discovery(cycle, item);
    latestDiscoveryClaimed = false;
    _upcomingDiscoveryItem = _nextEligibleDiscoveryItem(
      cycle: _currentMysteryCycle,
    );
  }

  bool get canMultiplyCompletion =>
      firstCampaignClear &&
      activeId?.mode == PlayMode.levels &&
      !storageError &&
      !_wallet.contains('journey/multiplier/${activeId?.level}');

  void selectCompletionMultiplier(int multiplier) {
    if (!canMultiplyCompletion ||
        selectedMultiplier != null ||
        multiplier < 2 ||
        multiplier > 4)
      return;
    selectedMultiplier = multiplier;
    feedback(HapticEvent.multiplierStop, SoundEvent.multiplierStop);
    notifyListeners();
  }

  /// Captures the eligible completion before the ad opens. The SDK can finish
  /// after the player leaves the results screen.
  Future<bool> Function(String)? completionRewardCallback() {
    final id = activeId;
    final multiplier = selectedMultiplier;
    if (!canMultiplyCompletion || id == null || multiplier == null) return null;
    final level = id.level;
    return (_) async {
      if (_disposed ||
          !_wallet.add(
            'journey/multiplier/$level',
            'Level $level video bonus',
            economy.completionBonusCoins(multiplier, coins: completionCoins),
            _today(),
          ))
        return false;
      notifyListeners();
      return flush();
    };
  }

  Future<bool> Function(String)? mysteryRewardCallback(Discovery offer) {
    if (_pendingDiscoveries[offer.number] != offer.item || storageError)
      return null;
    final resolved = displayedDiscovery(offer);
    return (receipt) => _claimMystery(offer, resolved, receipt);
  }

  Future<bool> claimFreeMystery(Discovery offer) =>
      _claimMystery(offer, displayedDiscovery(offer), null);

  Future<bool> _claimMystery(
    Discovery offer,
    Discovery resolved,
    String? eventId,
  ) async {
    while (_transactionWrite != null) {
      await _transactionWrite;
    }
    final txId = 'journey/mystery/${offer.number}';
    if (_disposed ||
        storageError ||
        _claimedMysteries.contains(offer.number) ||
        _pendingDiscoveries[offer.number] != offer.item ||
        _alreadyPaid(txId) ||
        (eventId == null && resolved.choice == null) ||
        (eventId != null && !_validReceipt(eventId)) ||
        _ownsDiscoveryItem(resolved.item))
      return false;
    final previousHints = _hintBalance;
    final walletSnap = _wallet.snapshot();
    final prevBoostCount = resolved.boost != null
        ? progression.inventory[resolved.boost!.name]
        : null;
    if (resolved.choice case final choice?) {
      final amount = eventId == null ? choice.free : choice.enhanced;
      if (choice.hints) {
        _hintBalance += amount;
        _hintEvents.add(txId);
      } else if (!_wallet.add(txId, 'Mystery reward', amount, _today())) {
        return false;
      }
    } else if (resolved.boost case final boost?) {
      progression.inventory.update(
        boost.name,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    } else if (resolved.tip case final tip?) {
      _ownedTips.add(tip);
    } else if (resolved.theme case final theme?) {
      _owned.add(theme);
      _awardAchievements();
    } else {
      return false;
    }
    _pendingDiscoveries.remove(offer.number);
    _claimedMysteries.add(offer.number);
    final addedEvent = eventId != null && _hintEvents.add(eventId);
    final saved = await _persistTransaction(() {
      _wallet.restore(walletSnap);
      _hintBalance = previousHints;
      _hintEvents.remove(txId);
      _pendingDiscoveries[offer.number] = offer.item;
      if (resolved.boost case final boost?) {
        if (prevBoostCount == null) {
          progression.inventory.remove(boost.name);
        } else {
          progression.inventory[boost.name] = prevBoostCount;
        }
      } else if (resolved.tip case final tip?) {
        _ownedTips.remove(tip);
      } else if (resolved.theme case final theme?) {
        _owned.remove(theme);
      }
      _claimedMysteries.remove(offer.number);
      if (addedEvent) _hintEvents.remove(eventId);
    });
    if (!saved) return false;
    if (latestDiscovery?.number == offer.number) {
      latestDiscovery = eventId == null
          ? Discovery(
              offer.number,
              resolved.isHints ? 'hints/1' : 'coins/${resolved.choice!.free}',
            )
          : resolved;
      latestDiscoveryClaimed = true;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  void skipLatestDiscovery() {
    if (latestDiscovery == null || latestDiscoveryClaimed) return;
    latestDiscovery = null;
    latestDiscoveryClaimed = false;
    notifyListeners();
  }

  int lastReward = 0;
  List<NativeAchievement> recentAchievements = const [];
  int achievementRevision = 0;
  bool newBest = false;
  bool completedThisVisit = false;
  bool correctedByHint = false;
  late final HapticService haptic;
  late final SoundService sound;
  final _attempts = <String, dynamic>{};
  final _results = <String, RunResult>{};
  final _campaign = CampaignHistory();
  bool _paged = false;
  final _legacyLevels = <int>{};
  void _putLevel(int level, RunResult? result, int stars) {
    _campaign.set(level, result, stars);
    if (!_paged) {
      if (result == null) {
        _legacyLevels.remove(level);
      } else {
        _legacyLevels.add(level);
      }
      if (_legacyLevels.length >= 2048) {
        _paged = true;
        _legacyLevels.clear();
      }
    }
  }

  final elapsed = ValueNotifier(Duration.zero);
  final _watch = Stopwatch();
  Timer? _tick;
  Timer? _saveTimer;
  Future<bool> _pendingWrite = Future.value(true);
  var _baseTime = Duration.zero;
  var _request = 0;
  var _foreground = true;
  var _disposed = false;
  var _inPlay = false;
  var _started = false;
  var _usedClear = false;
  late final AchievementLedger _achievements;
  GameController? _game;
  PuzzleId? activeId;
  bool loading = false;
  String? loadError;
  bool storageError = false;
  bool _completionSaved = true;
  bool _completionSaving = false;

  /// Completion rewards and navigation are available only after the complete
  /// result snapshot has reached local storage.
  bool get completionSaved => _completionSaved;

  bool get completionSaving => _completionSaving;

  Future<bool>? _completionWrite;
  Future<bool>? _transactionWrite;

  Future<bool> _persistTransaction(void Function() rollback) {
    final write = _writeSnapshot().then((saved) {
      if (!saved) rollback();
      _transactionWrite = null;
      return saved;
    });
    _transactionWrite = write;
    return write;
  }

  Future<bool> retryCompletionSave() {
    if (_disposed || !complete || _completionSaved || _completionSaving) {
      return Future.value(false);
    }
    if (activeId?.mode == PlayMode.levels) {
      _edited();
      return _completionWrite!;
    }
    return _saveCompletion();
  }

  Future<bool> _saveCompletion({void Function()? rollback}) async {
    final request = _request;
    _completionSaved = false;
    _completionSaving = true;
    final pending = rollback == null ? flush() : _persistTransaction(rollback);
    notifyListeners();
    final saved = await pending;
    if (_disposed || request != _request) return saved;
    _completionSaving = false;
    _completionSaved = saved;
    if (activeId?.mode == PlayMode.daily) {
      dailyRewardsSaved = saved;
    }
    if (saved) feedback(HapticEvent.puzzleComplete, SoundEvent.puzzleComplete);
    notifyListeners();
    return saved;
  }

  /// Capture just the affected level and completion counters. A large
  /// campaign never copies its entire results history to settle one clear.
  void Function() _campaignRollback(PuzzleId id) {
    final wallet = _wallet.snapshot();
    final result = _campaign.get(id.level);
    final stars = _campaign.stars(id.level);
    final attempt = _attempts[id.key];
    final chapter = chapterFor(id.level);
    final hadChest = _chapterChests.contains(chapter);
    final beforeHighestUnlocked = _highestUnlocked;
    final beforeLevelsSolved = _levelsSolved;
    final beforeCampaignStars = _campaignStars;
    final beforeZeroStarClears = _zeroStarClears;
    final beforeOneStarClears = _oneStarClears;
    final beforeTwoStarClears = _twoStarClears;
    final beforeThreeStarClears = _threeStarClears;
    final beforeJourneyClears = _journeyClears;
    final beforePrecision = _achievements.precision;
    final beforeUpcomingDiscoveryItem = _upcomingDiscoveryItem;
    final beforeLatestDiscovery = latestDiscovery;
    final beforeLatestDiscoveryClaimed = latestDiscoveryClaimed;
    final beforeDiscoveryStartPercent = discoveryStartPercent;
    final beforeChapterCompletedThisVisit = chapterCompletedThisVisit;
    final beforeFirstCampaignClear = firstCampaignClear;
    final beforeNewBest = newBest;
    final beforeCompletedThisVisit = completedThisVisit;
    final beforeLastReward = lastReward;
    final beforeCompletionCoins = completionCoins;
    final beforeEarnedStarCoins = earnedStarCoins;
    final beforeAttemptStars = attemptStars;
    final beforePreviousAttemptBestStars = previousAttemptBestStars;
    final beforeAchievementRevision = achievementRevision;
    final beforeRecentAchievements = recentAchievements;
    final activity = List.of(_prefs.notifications.activityTimestamps);
    return () {
      _wallet.restore(wallet);
      _putLevel(id.level, result, stars ?? 0);
      if (attempt != null) _attempts[id.key] = attempt;
      if (!hadChest) _chapterChests.remove(chapter);
      _highestUnlocked = beforeHighestUnlocked;
      _levelsSolved = beforeLevelsSolved;
      _campaignStars = beforeCampaignStars;
      _zeroStarClears = beforeZeroStarClears;
      _oneStarClears = beforeOneStarClears;
      _twoStarClears = beforeTwoStarClears;
      _threeStarClears = beforeThreeStarClears;
      if (_journeyClears > beforeJourneyClears &&
          _journeyClears % discoveryInterval == 0) {
        _pendingDiscoveries.remove(_journeyClears ~/ discoveryInterval);
      }
      _journeyClears = beforeJourneyClears;
      _achievements.precision = beforePrecision;
      _upcomingDiscoveryItem = beforeUpcomingDiscoveryItem;
      latestDiscovery = beforeLatestDiscovery;
      latestDiscoveryClaimed = beforeLatestDiscoveryClaimed;
      discoveryStartPercent = beforeDiscoveryStartPercent;
      chapterCompletedThisVisit = beforeChapterCompletedThisVisit;
      firstCampaignClear = beforeFirstCampaignClear;
      newBest = beforeNewBest;
      completedThisVisit = beforeCompletedThisVisit;
      lastReward = beforeLastReward;
      completionCoins = beforeCompletionCoins;
      earnedStarCoins = beforeEarnedStarCoins;
      attemptStars = beforeAttemptStars;
      previousAttemptBestStars = beforePreviousAttemptBestStars;
      achievementRevision = beforeAchievementRevision;
      recentAchievements = beforeRecentAchievements;
      _prefs.notifications.activityTimestamps
        ..clear()
        ..addAll(activity);
    };
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : {};

  final _legacyOnly = <String>{};
  final _legacyDaily = <String, dynamic>{};
  bool legacyDaily(PuzzleId id) => _legacyOnly.contains(id.key);
  PuzzleId get daily => PuzzleId.daily(todayKey);
  PathwiseTheme get theme =>
      ownsTheme(_prefs.theme) ? _prefs.theme : PathwiseTheme.field;
  bool get haptics => _prefs.haptics;
  bool get soundEnabled => _prefs.soundEnabled;
  double get soundVolume => _prefs.soundVolume;
  bool get suggestSharing => _prefs.suggestSharing;
  NotificationPreferences get notificationPreferences => _prefs.notifications;
  int get qualifyingDailies => _achievements.eligibleDailies;
  bool get dailySolvedToday => result(daily) != null;
  bool get streakQualifiedToday => streak.lastEarned == todayKey;
  bool get streakProtectedToday => streak.days[todayKey] == 'protected';

  void updateNotificationPreferences(
    void Function(NotificationPreferences prefs) mutate,
  ) {
    mutate(_prefs.notifications);
    notifyListeners();
    unawaited(flush());
  }

  void feedback(HapticEvent? hapticEvent, SoundEvent? soundEvent) {
    if (hapticEvent != null) haptic.trigger(hapticEvent);
    if (soundEvent != null) sound.play(soundEvent);
  }

  Map<AchievementMetric, int> get achievementCounters => {
    AchievementMetric.solves: solved,
    AchievementMetric.threeStar: _threeStarClears,
    AchievementMetric.hintFree: unassisted,
    AchievementMetric.precision: _achievements.precision,
    AchievementMetric.daily: _achievements.eligibleDailies,
    AchievementMetric.attackFinished: attackHighest > 0 ? 1 : 0,
    AchievementMetric.attackScore: attackBest,
    AchievementMetric.research: Research.values.fold(
      0,
      (sum, item) => sum + progression.rank(item),
    ),
    AchievementMetric.themes: _owned
        .where((theme) => economy.themePrice(theme) > 0)
        .length,
    AchievementMetric.tips: _ownedTips.length - 1,
    AchievementMetric.crates: progression.legendary,
  };

  bool _claimingNativeAchievement = false;

  bool nativeAchievementRewardClaimed(NativeAchievement item) =>
      _wallet.contains('native-achievement/${item.id}');

  Future<bool> claimNativeAchievementReward(NativeAchievement item) async {
    if (_disposed ||
        storageError ||
        _claimingNativeAchievement ||
        !nativeAchievements.contains(item) ||
        !item.earned(achievementCounters) ||
        nativeAchievementRewardClaimed(item)) {
      return false;
    }
    _claimingNativeAchievement = true;
    final snapshot = _wallet.snapshot();
    try {
      if (!_wallet.add(
        'native-achievement/${item.id}',
        '${item.name} achievement',
        economy.nativeAchievementCoins(item),
        _today(),
      )) {
        return false;
      }
      if (!await flush()) {
        _wallet.restore(snapshot);
        return false;
      }
      if (!_disposed) notifyListeners();
      return true;
    } finally {
      _claimingNativeAchievement = false;
    }
  }

  bool get achievementProgressNeedsOwner => _achievements.owner == null;

  bool achievementsBelongToOtherAccount(String account) =>
      _achievements.owner != null && _achievements.owner != account;

  Future<bool> bindAchievementProgress(String account) async {
    if (_disposed ||
        storageError ||
        achievementsBelongToOtherAccount(account)) {
      return false;
    }
    _achievements.owner = account;
    return flush();
  }

  Future<bool> confirmAchievements(String account, Map<String, int> progress) {
    if (_disposed || storageError) return Future.value(false);
    if (mapEquals(_achievements.confirmed[account], progress)) {
      return Future.value(true);
    }
    _achievements.confirm(account, progress);
    return flush();
  }

  Puzzle? get puzzle => _game?.puzzle;
  List<int> get path => _game?.path ?? const [];
  int? get tip => _game?.tip;
  int? get hintCell => _game?.hintCell;
  int get hintsUsed => _game?.hintsUsed ?? 0;
  int get nextCheckpoint => _game?.nextCheckpoint ?? 1;
  bool get endedEarly => puzzle != null && !complete && tip == puzzle!.finish;
  bool get complete => _game?.complete ?? false;
  bool get isDrawing => _game?.isDrawing ?? false;
  bool get canUndo => _game?.canUndo ?? false;
  bool get canClear => !complete && (path.length > 1 || hintCell != null);
  bool get canHint => _canPlay && (_game?.canHint ?? false) && _hintBalance > 0;
  bool hasAttempt(PuzzleId id) => _attempts.containsKey(id.key);
  @visibleForTesting
  void addElapsedForTest(Duration delta) {
    _baseTime += delta;
    elapsed.value += delta;
  }

  RunResult? result(PuzzleId id) =>
      id.mode == PlayMode.levels ? _campaign.get(id.level) : _results[id.key];

  /// Highest earned star rating (0–3) for a completed campaign level, or null
  /// if not yet completed.
  int? starsFor(PuzzleId id) =>
      id.mode == PlayMode.levels ? _campaign.stars(id.level) : null;

  StarThresholds? get activeStarThresholds =>
      _game != null && activeId?.mode == PlayMode.levels
      ? starThresholdsForBoard(_game!.board)
      : null;
  int get solved => _results.length + _campaign.count;
  int get unassisted =>
      _campaign.unassisted +
      _results.values.where((value) => value.unassisted).length;
  int get levelsSolved => _levelsSolved;
  int get highestUnlocked => _highestUnlocked;

  int get ownedTipsCount =>
      hasPathTipPass ? PathTip.values.length : _ownedTips.length;
  int get researchRankCount => Research.values.fold(
    0,
    (sum, item) => sum + (progression.ranks[item.name] ?? 0),
  );
  ({int totalStars, int threeStar, int twoStar, int oneStar, int zeroStar})
  get campaignStarStats => (
    totalStars: _campaignStars,
    threeStar: _threeStarClears,
    twoStar: _twoStarClears,
    oneStar: _oneStarClears,
    zeroStar: _zeroStarClears,
  );
  bool canPlayLevel(int level) =>
      level > 0 &&
      ((kDebugMode && debugLevelAccess) ||
          developerMode ||
          level <= highestUnlocked);
  int get coinBalance => _wallet.balance;
  int get coinsEarned => _wallet.earned;
  int get coinsSpent => _wallet.spent;
  List<CoinTransaction> get transactions =>
      _wallet.history.toList().reversed.map((tx) {
        if (tx.id.startsWith('trail/') ||
            tx.id.startsWith('notes/') ||
            tx.id == 'achievement/cleanTrail' ||
            tx.id == 'achievement/expeditionClear') {
          return CoinTransaction(
            tx.id,
            'Previous mode reward',
            tx.amount,
            tx.date,
          );
        }
        return tx;
      }).toList();
  ThemeStage themeRank(PathwiseTheme t) =>
      ThemeStage.fromRank(progression.themeRanks[t.name]);
  ThemeStage themeStyle(PathwiseTheme t) => !ownsTheme(t)
      ? ThemeStage.original
      : ThemeStage.fromRank(
          min(
            progression.themeStyles[t.name] ?? themeRank(t).index,
            themeRank(t).index,
          ),
        );

  Future<bool> applyThemeStage(PathwiseTheme t, ThemeStage stage) =>
      _saveProgressionMutation(() {
        if (!ownsTheme(t) || _cosmeticMutation) return false;
        final rank = themeRank(t);
        if (stage.index > rank.index) {
          if (rank.next != stage ||
              !_wallet.add(
                'themeMastery/${t.name}/${stage.name}',
                '${t.label} · ${stage.title}',
                -stage.price,
                _today(),
              ))
            return false;
          progression.themeRanks[t.name] = stage.index;
        }
        progression.themeStyles[t.name] = stage.index;
        return true;
      });

  bool ownsTheme(PathwiseTheme theme) => hasThemePass || _owned.contains(theme);
  int get ownedThemes =>
      hasThemePass ? PathwiseTheme.values.length : _owned.length;
  bool get hasThemePass => capabilities.contains(Capability.allThemes);
  bool get hasPathTipPass => capabilities.contains(Capability.allPathTips);
  bool hasAchievement(Achievement achievement) =>
      _wallet.contains('achievement/${achievement.name}');
  int get longestStreak => _longestStreak;
  Duration get playTime => Duration(
    milliseconds:
        _playMilliseconds +
        max(0, _watch.elapsedMilliseconds - _accountedMilliseconds),
  );

  static int? _levelFromKey(String id) =>
      id.startsWith('levels/') ? int.tryParse(id.substring(7)) : null;

  Future<bool> unlockTheme(PathwiseTheme theme) async {
    if (_cosmeticMutation || _disposed || ownsTheme(theme) || storageError) {
      return false;
    }
    _cosmeticMutation = true;
    final walletBefore = _wallet.snapshot();
    final themeBefore = _prefs.theme;
    final revisionBefore = achievementRevision;
    final countsBefore = Map<String, int>.of(activity.counts);
    final balancesBefore = Map<String, int>.of(activity.balances);
    try {
      if (!_wallet.add(
        'theme/${theme.name}',
        'Unlocked ${theme.label}',
        -economy.themePrice(theme),
        _today(),
      )) {
        return false;
      }
      _owned.add(theme);
      achievementRevision++;
      activity.event(EconomyEvent.themeBought, coinBalance);
      _prefs.theme = theme;
      _awardAchievements();
      if (!await flush()) {
        _wallet.restore(walletBefore);
        _owned.remove(theme);
        _prefs.theme = themeBefore;
        achievementRevision = revisionBefore;
        activity.counts
          ..clear()
          ..addAll(countsBefore);
        activity.balances
          ..clear()
          ..addAll(balancesBefore);
        if (!_disposed) notifyListeners();
        return false;
      }
      feedback(HapticEvent.cosmetic, SoundEvent.cosmetic);
      if (!_disposed) notifyListeners();
      return true;
    } finally {
      _cosmeticMutation = false;
    }
  }

  late final EconomyActivity activity;
  void recordActivity(EconomyEvent event, [int count = 1]) {
    activity.event(event, coinBalance, count);
    unawaited(flush());
  }

  BootTime? _lastFreeFortune;
  int get fortuneWait => freeFortuneWait(_lastFreeFortune, _bootTime());

  ({String id, FortunePrize prize})? _pendingFortune;
  FortunePrize? get pendingFortune => _pendingFortune?.prize;
  bool _settlingFortune = false;

  Future<bool> settleFortune(FortunePrize prize) async {
    final pending = _pendingFortune;
    if (_disposed ||
        _settlingFortune ||
        pending == null ||
        !identical(pending.prize, prize)) {
      return false;
    }
    _settlingFortune = true;
    final walletBefore = _wallet.snapshot();
    final activityBefore = [
      for (final data in [activity.counts, activity.prizes, activity.balances])
        (data, Map<String, int>.of(data)),
    ];
    if (_wallet.add(
      pending.id,
      'Fortune Wheel · ${prize.label}',
      prize.coins,
      _today(),
    )) {
      activity.prize(prize.label, 1);
      activity.event(
        pending.id.startsWith('wheel/free/')
            ? EconomyEvent.wheelFree
            : EconomyEvent.wheelVideo,
        coinBalance,
      );
    }
    _pendingFortune = null;
    final saved = await flush();
    _settlingFortune = false;
    if (saved) {
      feedback(HapticEvent.wheelResult, SoundEvent.wheelResult);
    } else {
      _wallet.restore(walletBefore);
      _pendingFortune = pending;
      for (final (data, original) in activityBefore) {
        data
          ..clear()
          ..addAll(original);
      }
    }
    if (!_disposed) notifyListeners();
    return saved;
  }

  /// Video spins have no local daily cap. They need a working clock and a
  /// healthy save.
  bool get fortuneVideoAvailable =>
      !_disposed && !storageError && _bootTime() != null;

  Future<FortunePrize?> spinRewardedFortune(
    FortuneCatalog catalog,
    String event, {
    Random? random,
  }) async {
    if (!onlineReady) return null;
    final now = _bootTime();
    final id = 'wheel/video/$event';
    if (_settlingFortune ||
        _pendingFortune != null ||
        now == null ||
        !fortuneVideoAvailable ||
        _wallet.contains(id) ||
        !_hintEvents.add(id)) {
      return null;
    }
    final prize = catalog.pick((random ?? Random.secure()).nextInt(100));
    _pendingFortune = (id: id, prize: prize);
    final saved = await flush();
    if (!saved) {
      _hintEvents.remove(id);
      _pendingFortune = null;
      return null;
    }
    if (!_disposed) notifyListeners();
    return prize;
  }

  Future<FortunePrize?> spinFreeFortune(
    FortuneCatalog catalog, {
    Random? random,
  }) async {
    final clock = _bootTime();
    if (_disposed ||
        storageError ||
        _settlingFortune ||
        _pendingFortune != null ||
        clock == null ||
        freeFortuneWait(_lastFreeFortune, clock) != 0) {
      return null;
    }
    final prize = catalog.pick((random ?? Random.secure()).nextInt(100));
    final previousSpin = _lastFreeFortune;
    _lastFreeFortune = clock;
    _pendingFortune = (
      id: 'wheel/free/${clock.boot}/${clock.milliseconds}',
      prize: prize,
    );
    final saved = await flush();
    if (!saved) {
      _pendingFortune = null;
      _lastFreeFortune = previousSpin;
    }
    if (!_disposed) notifyListeners();
    return saved ? prize : null;
  }

  final _coinAdDays = <String, String>{};
  String? _lastRewardedDay;
  bool get _rewardDayAvailable =>
      _lastRewardedDay == null || _localDay.compareTo(_lastRewardedDay!) >= 0;

  void _markRewardDay(String day) {
    if (_lastRewardedDay == null || day.compareTo(_lastRewardedDay!) > 0) {
      _lastRewardedDay = day;
    }
  }

  int get adsToday =>
      _coinAdDays.values.where((day) => day == _localDay).length;

  bool get canEarnAdBonus =>
      !storageError &&
      _rewardDayAvailable &&
      adsToday < economy.rewardedAdsPerDay;

  Future<bool> grantAdBonus(String id) async {
    if (!onlineReady) return false;
    if (_disposed || !canEarnAdBonus) return false;
    final now = _today();
    final day = dayKey(now);
    final reward = economy.rewardedAdCoins;
    final walletSnap = _wallet.snapshot();
    if (!_wallet.add('ad/$id', 'Coin video', reward, now)) {
      return false;
    }
    final prevDay = _coinAdDays[id];
    final prevLastDay = _lastRewardedDay;
    _coinAdDays[id] = day;
    _markRewardDay(day);

    if (!await flush()) {
      _wallet.restore(walletSnap);
      if (prevDay == null) {
        _coinAdDays.remove(id);
      } else {
        _coinAdDays[id] = prevDay;
      }
      _lastRewardedDay = prevLastDay;
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  /// Applies a verified Google Play product by ID through
  /// [applyVerifiedPurchase]. The only place that maps a product to its grant.
  Future<bool> applyVerifiedProduct(String grant, String product) =>
      applyVerifiedPurchase(
        grant,
        coins: storeProducts[product]?.coins ?? 0,
        hints: storeProducts[product]?.hints ?? 0,
        themes: product == themePassProduct,
        removeAds: product == removeAdsProduct,
        bundle: product == premiumProduct,
        pathTips: product == pathTipsProduct,
        cosmetics: product == cosmeticsProduct,
      );

  Future<bool> applyVerifiedPurchase(
    String grant, {
    required int coins,
    required bool themes,
    int hints = 0,
    bool removeAds = false,
    bool bundle = false,
    bool pathTips = false,
    bool cosmetics = false,
  }) async {
    if (_transactionWrite case final pending?) await pending;
    if (_disposed ||
        storageError ||
        (coins <= 0 &&
            hints <= 0 &&
            !themes &&
            !removeAds &&
            !bundle &&
            !pathTips &&
            !cosmetics)) {
      return false;
    }
    final hintEvent = 'purchase/$grant';
    final addedHints = hints > 0 && _hintEvents.add(hintEvent);
    if (addedHints) _hintBalance += hints;
    final prevPermanent = Set<String>.of(_permanent);
    final walletSnap = _wallet.snapshot();
    if (themes) _permanent.add(themePassProduct);
    if (removeAds) _permanent.add(removeAdsProduct);
    if (pathTips) _permanent.add(pathTipsProduct);
    if (cosmetics) _permanent.add(cosmeticsProduct);
    if (bundle) {
      _permanent.add(premiumProduct);
    }
    if (coins > 0) {
      _wallet.add('purchase/$grant', 'Google Play coin pack', coins, _today());
    }
    _awardAchievements();
    if (!await flush()) {
      if (addedHints) {
        _hintEvents.remove(hintEvent);
        _hintBalance -= hints;
      }
      _permanent
        ..clear()
        ..addAll(prevPermanent);
      _wallet.restore(walletSnap);
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  void _awardAchievements() {
    final conditions = {
      Achievement.trailhead: levelsSolved >= 1,
      Achievement.trailblazer: levelsSolved >= 12,
      Achievement.pathfinder: levelsSolved >= 50,
      Achievement.dailyHabit: streak.longest >= 3,
      Achievement.weeklyRitual: streak.longest >= 7,
      Achievement.unaided: unassisted >= 10,
      Achievement.collector: ownedThemes >= 6,
      Achievement.timeTrial: attackHighest >= 3,
      Achievement.twentyFive: levelsSolved >= 25,
      Achievement.hundred: levelsSolved >= 100,
      Achievement.fiveHundred: levelsSolved >= 500,
      Achievement.thousand: levelsSolved >= 1000,
      Achievement.researcher:
          Research.values.fold(
            0,
            (total, item) => total + progression.rank(item),
          ) >=
          10,
      Achievement.legendaryCrate: progression.legendary > 0,
    };
    for (final achievement in Achievement.values) {
      if (conditions[achievement]!) {
        _wallet.add(
          'achievement/${achievement.name}',
          achievement.title,
          achievement.coins + progression.effect(Research.mastery),
          _today(),
        );
      }
    }
  }

  int get dailySolved =>
      _results.keys.where((key) => key.startsWith('daily/')).length;

  Duration? best(PlayMode mode) {
    int? bestTime = mode == PlayMode.levels ? _campaign.best : null;
    for (final record in _results.entries) {
      if (_legacyOnly.contains(record.key)) continue;
      if (!record.key.startsWith('${mode.name}/')) continue;
      final time = record.value.milliseconds;
      if (bestTime == null || time < bestTime) bestTime = time;
    }
    return bestTime == null ? null : Duration(milliseconds: bestTime);
  }

  late final PlayStreak streak;
  int _freezeSerial = 0;
  DateTime get utcNow => _today().toUtc();
  String get todayKey => dayKey(_today().toUtc());
  String get _localDay => dayKey(_today());

  int? recentStreakDay;
  String? _rankedDay;
  int _rankedTime = 0;
  int get rankedDailyTime => _rankedDay == todayKey ? _rankedTime : 0;

  int? dailyRunMilliseconds;
  int? dailyRunHints;
  DailyResultKind? dailyResultKind;
  bool dailyImprovedBest = false;
  bool dailyRewardsSaved = false;
  int dailyStreakCoins = 0;

  /// Coins earned from the original completion of Daily Challenge [id],
  /// read from the persisted coin ledger, or null when no ledger record
  /// exists for that day.
  int? persistedDailyCoins(PuzzleId id) {
    if (id.mode != PlayMode.daily) return null;
    final day = id.value as String;
    final clearId = 'clear/${id.key}';
    final specialistId = 'daily-specialist/$day';
    final streakId = 'daily-streak-reward/$day';
    final hasRecord =
        _wallet.contains(clearId) ||
        _wallet.contains(specialistId) ||
        _wallet.contains(streakId);
    if (!hasRecord) return null;
    return _wallet.amountOf(clearId) +
        _wallet.amountOf(specialistId) +
        _wallet.amountOf(streakId);
  }

  String? get dailyRecoveryDate => streak.recoveryNext(todayKey);

  Future<bool> buyFreeze() async {
    if (_disposed || storageError) return false;
    streak.reconcile(todayKey);
    final streakSnap = streak.toJson();
    final walletSnap = _wallet.snapshot();
    if (streak.freezes >= economy.maxFreezes ||
        !_wallet.add(
          'freeze/$_freezeSerial',
          'Streak Freeze',
          -economy.freezePrice,
          _today(),
        )) {
      notifyListeners();
      await flush();
      return false;
    }
    _freezeSerial++;
    streak.freezes++;
    if (!await flush()) {
      _wallet.restore(walletSnap);
      _freezeSerial--;
      streak.freezes = streakSnap['freezes'] as int;
      return false;
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  int get dailyStreak {
    var day = PlayStreak.calendarDate(todayKey);
    if (result(PuzzleId.daily(dayKey(day))) == null) {
      day = day.subtract(const Duration(days: 1));
    }
    return _streakEnding(day);
  }

  int _streakEnding(DateTime day) {
    var count = 0;
    while (result(PuzzleId.daily(dayKey(day))) != null) {
      count++;
      day = day.subtract(const Duration(days: 1));
    }
    return count;
  }

  void _updateLongestStreak() {
    final days = [
      for (final key in _results.keys.where((key) => key.startsWith('daily/')))
        if (DateTime.tryParse('${key.substring(6)}T00:00:00Z') case final day?)
          day,
    ]..sort();
    DateTime? previous;
    var streak = 0;
    for (final day in days) {
      streak = previous != null && day.difference(previous).inDays == 1
          ? streak + 1
          : 1;
      _longestStreak = max(_longestStreak, streak);
      previous = day;
    }
  }

  Future<void> open(PuzzleId id, {bool replay = false}) async {
    // Finish the previous transaction before a new attempt can be edited
    // and closed. Otherwise its deferred flush may observe a detached board.
    if (_transactionWrite case final pending?) {
      final request = _request;
      await pending;
      if (_disposed || request != _request) return;
    }
    if (id.mode == PlayMode.levels && !canPlayLevel(id.level)) return;
    if (_inPlay) _leave();
    final request = ++_request;
    _pendingTutorials.clear();
    activeId = id;
    _inPlay = true;
    _started = false;
    _usedClear = false;
    _game = null;
    _watch.reset();
    _accountedMilliseconds = 0;
    lastReward = 0;
    _completionSaved = true;
    _completionSaving = false;
    completionCoins = 0;
    attemptStars = 0;
    previousAttemptBestStars = 0;
    earnedStarCoins = 0;
    // Revisit unclaimed consumables before optional ad-only unlocks.
    final pending =
        _pendingDiscoveries.entries
            .where((entry) => Discovery(entry.key, entry.value).choice != null)
            .firstOrNull ??
        _pendingDiscoveries.entries.firstOrNull;
    latestDiscovery = id.mode == PlayMode.levels && pending != null
        ? Discovery(pending.key, pending.value)
        : null;
    latestDiscoveryClaimed = false;
    discoveryStartPercent = null;
    chapterCompletedThisVisit = false;
    firstCampaignClear = false;
    selectedMultiplier = null;
    recentStreakDay = null;
    dailyRunMilliseconds = null;
    dailyRunHints = null;
    dailyResultKind = null;
    dailyImprovedBest = false;
    dailyRewardsSaved = false;
    dailyStreakCoins = 0;
    recentAchievements = const [];
    newBest = false;
    completedThisVisit = false;
    correctedByHint = false;
    _baseTime = Duration.zero;
    elapsed.value = Duration.zero;
    loadError = null;
    levelUnavailable = null;
    loading = true;
    notifyListeners();

    final preparing = id.mode == PlayMode.attack ? _bootTime() : null;
    try {
      final catalogue = id.mode == PlayMode.levels && _loader == null
          ? _catalogue
          : null;
      final spec = id.spec;
      final following = id.following;
      final VerifiedPuzzle board;
      if (catalogue != null) {
        // A published level is read from its pack. The generator is never
        // asked for it, and nothing else stands in when the pack is missing.
        _puzzles.retain(const []);
        unawaited(_catalogueSync?.prefetchFor(id.level));
        board = await catalogue.load(id.level);
      } else {
        _puzzles.retain([spec, if (following != null) following.spec]);
        board = await (_loader?.call(spec) ?? _puzzles.load(spec));
      }
      if (_disposed || request != _request) return;
      final ready = preparing == null ? null : _bootTime();
      if (preparing != null && ready != null && ready.boot == preparing.boot) {
        // Time spent preparing a board belongs to neither the run nor the solve.
        attack?.credit(ready.milliseconds - preparing.milliseconds);
        refreshAttackClock();
      }
      if (_loader == null && catalogue == null && following != null) {
        _puzzles.prefetch(following.spec);
      }
      final game = GameController(board);
      _game = game;
      if (id.mode != PlayMode.attack) {
        _pendingTutorials.addAll(
          unseenMechanics(board.puzzle, acknowledgedMechanics),
        );
      }
      final stored = _map(replay ? null : _attempts[id.key]);
      final recorded = replay ? null : result(id);
      try {
        if (stored.isNotEmpty) {
          game.restore(
            List<int>.from(stored['path'] as List),
            (stored['history'] as List)
                .map((step) => List<int>.from(step as List))
                .toList(),
            stored['hints'] as int,
            stored['hintCell'] as int?,
          );
          final savedTime = stored['milliseconds'] as int;
          _baseTime = Duration(milliseconds: savedTime < 0 ? 0 : savedTime);
          _started = stored['started'] == true;
          _usedClear = stored['usedClear'] != false;
        } else if (recorded != null) {
          game.restore(board.solution, [], recorded.hints, null);
          _baseTime = Duration(milliseconds: recorded.milliseconds);
          if (id.mode == PlayMode.daily) {
            dailyResultKind = DailyResultKind.viewingSaved;
          }
        }
      } on TypeError {
        _attempts.remove(id.key);
      }
      if (replay) {
        _attempts.remove(id.key);
        unawaited(flush());
      }
    } on LevelUnavailable catch (error) {
      if (_disposed || request != _request) return;
      levelUnavailable = error;
      loadError = _unavailableMessage(error);
    } catch (_) {
      if (_disposed || request != _request) return;
      loadError = 'This puzzle couldn’t be prepared.';
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        _started = _game != null && _pendingTutorials.isEmpty && !complete;
        _processCrates();
        _syncClock();
        notifyListeners();
      }
    }
  }

  String _unavailableMessage(LevelUnavailable error) {
    final sync = _catalogueSync;
    if (sync == null && _catalogue is! PackCatalogue) {
      return error.detail ?? 'This level isn’t available in this build.';
    }
    if (error.availability == LevelAvailability.notPublished &&
        sync?.status.phase == SyncPhase.current) {
      return 'You’ve played every level published so far. New levels arrive '
          'with app updates.';
    }
    return switch (sync?.status.phase) {
      SyncPhase.downloading ||
      SyncPhase.checking => 'Downloading the next levels…',
      SyncPhase.waiting || SyncPhase.failed =>
        'The next levels need a connection. Other modes and the levels you '
            'already have work offline.',
      _ =>
        'The next set of levels isn’t on this device yet. Connect to the '
            'internet to download it. Other modes and the levels you have '
            'work offline.',
    };
  }

  bool canStep(int cell) => _game?.canStep(cell) ?? false;

  @override
  RejectedMove? rejectionFor(int cell) =>
      _inPlay && _foreground && _canPlay ? _game?.rejectionFor(cell) : null;

  @override
  void rejectHaptic([Object? token]) {
    haptic.trigger(HapticEvent.invalidMove, dedupeToken: token);
    sound.play(SoundEvent.invalidMove);
  }

  bool begin(int cell) {
    final game = _game;
    if (game == null || !_inPlay || !_foreground || !_canPlay) return false;
    haptic.resetRejectionDeduplication();
    final before = game.length;
    if (!game.begin(cell)) return false;
    if (game.length != before) {
      _edited();
    } else {
      feedback(HapticEvent.button, SoundEvent.step);
    }
    return true;
  }

  void step(int cell) {
    if (!_foreground || !_canPlay) return;
    final game = _game;
    if (game == null) return;
    final checkpoint = nextCheckpoint;
    final prevLen = game.length;
    final edit = game.step(cell);
    if (edit case RouteEdit.advance || RouteEdit.retract) {
      final path = game.path;
      final added = edit == RouteEdit.advance && path.length > prevLen
          ? path.sublist(prevLen)
          : const <int>[];
      _edited(
        connectedCheckpoint: nextCheckpoint > checkpoint,
        edit: edit,
        addedCells: added,
      );
    }
  }

  void end() {
    haptic.resetRejectionDeduplication();
    final changed = _game?.end() ?? false;
    if (changed) {
      _processCrates();
      _saveSoon();
    }
    // Always notify on stroke end so deferred offline notices or UI listeners
    // update cleanly even if the path did not change.
    notifyListeners();
  }

  void tap(int cell) {
    if (begin(cell)) end();
  }

  void undo() {
    if (!_canPlay || !(_game?.undo() ?? false)) return;
    _edited(edit: RouteEdit.retract);
  }

  void clear() {
    if (!_canPlay || !(_game?.clear() ?? false)) return;
    _usedClear = true;
    _edited(edit: RouteEdit.retract);
    unawaited(flush());
  }

  void hint() {
    if (!canHint) return;
    final used = hintsUsed;
    final conflict = _game!.routeConflicts;
    if (!_game!.hint(
      segment: used == 0
          ? 1
          : used == 1
          ? 3
          : 5,
    ))
      return;
    correctedByHint = conflict;
    if (activeId?.mode == PlayMode.attack) attack?.unassisted = false;
    _hintBalance--;
    feedback(HapticEvent.hint, SoundEvent.hint);
    _edited(fromHint: true);
    unawaited(flush());
  }

  void _celebrateAchievements(Map<AchievementMetric, int> previous) {
    final current = achievementCounters;
    if (!mapEquals(previous, current)) achievementRevision++;
    recentAchievements = [
      for (final item in nativeAchievements)
        if (item.earned(current) && !item.earned(previous)) item,
    ];
  }

  void _edited({
    bool connectedCheckpoint = false,
    RouteEdit edit = RouteEdit.advance,
    List<int> addedCells = const [],
    bool fromHint = false,
  }) {
    _started = true;
    if (_crateAnchor == null || complete) {
      _processCrates();
    }
    _syncClock();
    if (complete) {
      final id = activeId!;
      if (id.mode == PlayMode.attack) {
        final run = attack!;
        final now = _bootTime();
        _attempts.remove(id.key);
        if (now != null && run.clear(now)) {
          feedback(HapticEvent.puzzleComplete, SoundEvent.puzzleComplete);
          unawaited(flush());
          unawaited(open(PuzzleId.attack('${run.id}/${run.clears.length}')));
        } else {
          refreshAttackClock();
        }
        return;
      }
      final rollback = id.mode == PlayMode.levels
          ? _campaignRollback(id)
          : null;
      final previousAchievements = achievementCounters;
      final recoveringMissedDay =
          id.mode == PlayMode.daily &&
          id.value != todayKey &&
          streak.recoveryStart != null;
      final previous = result(id);
      final time = elapsed.value.inMilliseconds;
      final totalHints = hintsUsed;
      final legacy = _legacyOnly.remove(id.key);
      if (legacy && previous != null) {
        _legacyDaily[id.key] = {
          'milliseconds': previous.milliseconds,
          'hints': previous.hints,
          'unassisted': previous.unassisted,
        };
      }
      final improved =
          previous == null || legacy || time < previous.milliseconds;
      newBest = improved;
      if (id.mode == PlayMode.daily) {
        if (id.value == todayKey &&
            time > 0 &&
            totalHints == 0 &&
            !_usedClear &&
            (rankedDailyTime <= 0 || time < rankedDailyTime)) {
          _rankedDay = id.value as String;
          _rankedTime = time;
        }
        dailyRunMilliseconds = time;
        dailyRunHints = totalHints;
        dailyResultKind = previous == null
            ? DailyResultKind.firstCompletion
            : DailyResultKind.replayCompletion;
        dailyImprovedBest = !legacy && previous != null && improved;
      }
      completedThisVisit = true;
      final coinsBefore = coinBalance;
      final completedRun = (
        milliseconds: improved ? time : previous.milliseconds,
        hints: improved ? totalHints : previous.hints,
        unassisted: totalHints == 0 || (previous?.unassisted ?? false),
      );
      final mult = progression.multiplier(progressionTime);
      if (id.mode != PlayMode.levels) _results[id.key] = completedRun;
      var levelStars = 0;
      if (id.mode == PlayMode.levels) {
        final prevStars = previous == null ? 0 : (starsFor(id) ?? 0);
        levelStars = starThresholdsForBoard(_game!.board).rate(time);
        final bestStars = max(prevStars, levelStars);
        attemptStars = levelStars;
        previousAttemptBestStars = prevStars;
        _putLevel(id.level, completedRun, bestStars);
        _recordCampaignStars(
          oldStars: previous == null ? null : prevStars,
          newStars: bestStars,
        );
        if (previous != null && bestStars > prevStars) {
          for (var s = prevStars + 1; s <= bestStars; s++) {
            _wallet.add(
              'star/${id.key}/$s',
              'Level ${id.level} $s-star bonus',
              mult,
              _today(),
            );
          }
          earnedStarCoins = coinBalance - coinsBefore;
        }
      }
      if (previous == null) {
        if (totalHints == 0 && !_usedClear) {
          _achievements.precision++;
        }
        if (id.mode == PlayMode.levels) {
          _levelsSolved++;
          _advanceJourney(id.level);
          _highestUnlocked = max(_highestUnlocked, id.level + 1);
          earnedStarCoins = levelStars * mult;
        }
        final goldenBonus = totalHints == 0
            ? progression.effect(Research.golden)
            : 0;
        final coinsEarned = id.mode == PlayMode.levels
            ? economy.campaignClearCoins(
                chapter: chapterFor(id.level),
                multiplier: mult,
                magnetBonus: progression.effect(Research.magnet),
                goldenBonus: goldenBonus,
                momentumBonus: _levelsSolved % 5 == 0
                    ? progression.effect(Research.momentum)
                    : 0,
                stars: levelStars,
              )
            : economy.dailyClearCoins(
                priorEligibleDays: qualifyingDailies,
                chapter: chapterFor(highestUnlocked),
                multiplier: mult,
                fortuneBonus: progression.effect(Research.fortune),
                goldenBonus: goldenBonus,
              );
        if (!recoveringMissedDay) {
          _wallet.add(
            'clear/${id.key}',
            'Completed ${id.title}',
            coinsEarned,
            _today(),
          );
        }
        completionCoins = coinBalance - coinsBefore;
        if (id.mode == PlayMode.daily) {
          _achievements.daily(id.value as String, _bootTime());
          _updateLongestStreak();
        }
      }
      if (id.mode == PlayMode.daily) {
        final day = id.value as String;
        final today = todayKey;
        final recoveryDay = streak.recoveryNext(today);
        final advanced = recoveryDay == day
            ? streak.completeRecovery(day, today).isNotEmpty
            : previous == null &&
                  day == today &&
                  recoveryDay == null &&
                  streak.qualify(today);
        if (advanced && previous == null) {
          recentStreakDay = streak.count;
          if (streak.count % 7 == 0) {
            final specialist = progression.effect(Research.specialist);
            if (specialist > 0 &&
                _wallet.add(
                  'daily-specialist/$day',
                  'Daily Specialist',
                  specialist,
                  _today(),
                )) {
              dailyStreakCoins += specialist;
            }
          }
          final extra =
              economy.dailyStreakReward(streak.count) -
              economy.clearReward(PlayMode.daily);
          if (extra > 0 &&
              _wallet.add(
                'daily-streak-reward/$day',
                'Daily streak reward',
                extra,
                _today(),
              )) {
            dailyStreakCoins += extra;
          }
        }
      }
      if (!recoveringMissedDay) _awardAchievements();
      lastReward = coinBalance - coinsBefore;
      if (!recoveringMissedDay) _celebrateAchievements(previousAchievements);
      _attempts.remove(id.key);
      _prefs.notifications.recordActivity(_wallClock().millisecondsSinceEpoch);
      _completionWrite = _saveCompletion(rollback: rollback);
      return;
    } else if (!fromHint) {
      _emitMoveFeedback(
        game: _game!,
        edit: edit,
        connectedCheckpoint: connectedCheckpoint,
        addedCells: addedCells,
      );
      _saveSoon();
    } else {
      _saveSoon();
    }
    notifyListeners();
  }

  void _emitMoveFeedback({
    required GameController game,
    required RouteEdit edit,
    required bool connectedCheckpoint,
    required List<int> addedCells,
  }) {
    if (edit == RouteEdit.retract) {
      feedback(HapticEvent.retract, SoundEvent.retract);
      return;
    }
    final puzzle = game.puzzle;
    if (addedCells.isNotEmpty) {
      final portal = puzzle.portal;
      if (portal != null &&
          addedCells.any((cell) => puzzle.portalPartner(cell) != null) &&
          game.path.contains(portal.$1) &&
          game.path.contains(portal.$2)) {
        feedback(HapticEvent.portal, SoundEvent.portal);
        return;
      }
      final gate = puzzle.gate;
      if (gate != null && addedCells.contains(gate.$2)) {
        feedback(HapticEvent.gateUnlocked, SoundEvent.gateUnlocked);
        return;
      }
      if (gate != null && addedCells.contains(gate.$1)) {
        feedback(HapticEvent.keyCollected, SoundEvent.keyCollected);
        return;
      }
      if (addedCells.any(puzzle.iceTiles.contains)) {
        feedback(HapticEvent.ice, SoundEvent.ice);
        return;
      }
    }
    if (game.tip == puzzle.finish || connectedCheckpoint) {
      feedback(HapticEvent.checkpoint, SoundEvent.checkpoint);
    } else {
      feedback(HapticEvent.step, SoundEvent.step);
    }
  }

  /// Emits the same movement feedback as gameplay for an isolated practice
  /// controller. One route edit can include several forced ice or portal cells.
  bool beginPracticeStroke(GameController game, int cell) =>
      _practiceEdit(game, () => game.begin(cell));

  bool stepPracticeStroke(GameController game, int cell) =>
      _practiceEdit(game, () => game.step(cell) != RouteEdit.none);

  bool _practiceEdit(GameController game, bool Function() edit) {
    final previousLength = game.length;
    final previousCheckpoint = game.nextCheckpoint;
    if (!edit()) return false;
    if (game.complete) {
      feedback(HapticEvent.puzzleComplete, SoundEvent.puzzleComplete);
    } else if (game.length == previousLength) {
      feedback(HapticEvent.button, SoundEvent.step);
    } else {
      final advanced = game.length > previousLength;
      _emitMoveFeedback(
        game: game,
        edit: advanced ? RouteEdit.advance : RouteEdit.retract,
        connectedCheckpoint: game.nextCheckpoint > previousCheckpoint,
        addedCells: advanced ? game.path.sublist(previousLength) : const [],
      );
    }
    return true;
  }

  Future<bool> completeLevelOneFromDemo() async {
    final id = const PuzzleId.level(1);
    if (_transactionWrite case final pending?) {
      if (!await pending) return false;
    }
    if (result(id) != null) return true;
    final rollback = _campaignRollback(id);
    final previousAchievements = achievementCounters;
    final coinsBefore = coinBalance;

    final demoStars = starThresholdsForBoard(levelOneBoard).rate(15000);
    _putLevel(id.level, (
      milliseconds: 15000,
      hints: 0,
      unassisted: true,
    ), demoStars);
    _recordCampaignStars(oldStars: null, newStars: demoStars);
    _achievements.precision++;
    _levelsSolved++;
    _advanceJourney(1);
    _highestUnlocked = max(_highestUnlocked, 2);
    _wallet.add(
      'clear/${id.key}',
      'Completed ${id.title}',
      economy.campaignClearCoins(
        multiplier: progression.multiplier(progressionTime),
        magnetBonus: progression.effect(Research.magnet),
        goldenBonus: progression.effect(Research.golden),
        momentumBonus: 0,
        stars: demoStars,
      ),
      _today(),
    );
    _awardAchievements();
    lastReward = coinBalance - coinsBefore;
    _celebrateAchievements(previousAchievements);
    _attempts.remove(id.key);
    final saved = await _persistTransaction(rollback);
    if (!_disposed) {
      notifyListeners();
    }
    return saved;
  }

  void close() {
    _leave();
    _game = null;
    activeId = null;
    loading = false;
    notifyListeners();
  }

  void _leave() {
    _request++;
    _processCrates(ending: true);
    _game?.end();
    _inPlay = false;
    _syncClock();
    unawaited(flush());
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    haptic.setForeground(foreground);
    sound.setForeground(foreground);
    if (!foreground) {
      _game?.end();
      if (!_crateRevealed) _fallingCrate = null;
    }
    _processCrates();
    _syncClock();
    if (!foreground) unawaited(flush());
    notifyListeners();
  }

  void setAdPlaying(bool playing) {
    haptic.setAdPlaying(playing);
    sound.setAdPlaying(playing);
  }

  void refreshDate() {
    final before = jsonEncode(streak.toJson());
    streak.reconcile(todayKey);
    if (before != jsonEncode(streak.toJson())) unawaited(flush());
    notifyListeners();
  }

  void setTheme(PathwiseTheme theme) {
    if (_cosmeticMutation || !ownsTheme(theme)) return;
    _prefs.theme = theme;
    feedback(HapticEvent.cosmetic, SoundEvent.cosmetic);
    notifyListeners();
    unawaited(flush());
  }

  void setHaptics(bool enabled) {
    _prefs.haptics = enabled;
    haptic.enabled = enabled;
    if (enabled) haptic.trigger(HapticEvent.toggle);
    notifyListeners();
    unawaited(flush());
  }

  void setSoundEnabled(bool enabled) {
    _prefs.soundEnabled = enabled;
    sound.enabled = enabled;
    if (enabled) sound.play(SoundEvent.toggle);
    notifyListeners();
    unawaited(flush());
  }

  void setSoundVolume(double volume, {bool preview = false}) {
    final clamped = volume.clamp(0.0, 1.0).toDouble();
    _prefs.soundVolume = clamped;
    sound.volume = clamped;
    if (preview && _prefs.soundEnabled) {
      sound.playVolumePreview();
    }
    notifyListeners();
    unawaited(flush());
  }

  void setSharingSuggestions(bool enabled) {
    _prefs.suggestSharing = enabled;
    notifyListeners();
    unawaited(flush());
  }

  void _syncClock() {
    final shouldRun =
        _foreground && _inPlay && _started && !complete && _canPlay;
    if (shouldRun && !_watch.isRunning) {
      _watch.start();
      _tick = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _clock(),
      );
    } else if (!shouldRun && _watch.isRunning) {
      _watch.stop();
      _tick?.cancel();
      _tick = null;
    }
    _clock();
  }

  void _clock() => elapsed.value = _baseTime + _watch.elapsed;

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(flush()),
    );
  }

  late bool _levelOneDemoSeen;
  bool get shouldOfferLevelOneDemo => !_levelOneDemoSeen && !storageError;

  Future<bool> markLevelOneDemoSeen() async {
    if (!shouldOfferLevelOneDemo) return false;
    _levelOneDemoSeen = true;
    return flush();
  }

  Future<bool> flush() {
    // Lifecycle or cloud checkpoints must take their snapshot after any
    // failed completion or reward transaction has rolled back.
    if (_transactionWrite case final pending?) {
      return pending.then((_) => flush());
    }
    return _writeSnapshot();
  }

  Future<bool> _writeSnapshot() {
    _unsavedCrateTime = 0;
    _playMilliseconds += max(
      0,
      _watch.elapsedMilliseconds - _accountedMilliseconds,
    );
    _accountedMilliseconds = _watch.elapsedMilliseconds;
    _saveTimer?.cancel();
    _saveTimer = null;
    final id = activeId;
    final game = _game;
    if (id != null &&
        game != null &&
        !complete &&
        _started &&
        _gameplayAllowed) {
      _attempts[id.key] = {
        'path': game.path,
        'history': game.history,
        'hints': hintsUsed,
        'hintCell': hintCell,
        'started': _started,
        'usedClear': _usedClear,
        'milliseconds': (_baseTime + _watch.elapsed).inMilliseconds,
      };
    }
    final snapshot = _snapshotMap();
    final payload = jsonEncode(snapshot);
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await storage.persist(snapshot, payload);
        if (onPersisted != null) {
          final saved = jsonDecode(payload) as Map<String, dynamic>;
          if (snapshot.containsKey(pagesKey))
            saved[pagesKey] = snapshot[pagesKey];
          onPersisted!(saved);
        }
        if (storageError && !_disposed) {
          storageError = false;
          notifyListeners();
        }
        return true;
      } catch (_) {
        if (!storageError && !_disposed) {
          storageError = true;
          notifyListeners();
        }
        return false;
      }
    });
    return _pendingWrite;
  }

  /// The complete device save. Cloud sync uses the same map as its payload.
  Map<String, dynamic> snapshotMap() => _snapshotMap();

  Map<String, dynamic> _legacyResult(int level) {
    final run = _campaign.get(level)!;
    return {
      'milliseconds': run.milliseconds,
      'hints': run.hints,
      'unassisted': run.unassisted,
      'stars': _campaign.stars(level),
    };
  }

  bool get _usePages => _paged || !_wallet.archive.isEmpty;
  Map<String, dynamic> _snapshotMap() => {
    if (_usePages)
      ..._campaign.save(_wallet.archive)
    else
      'schemaVersion': GameStateStorage.schemaVersion,
    if (_journeyClears != 0 ||
        _upcomingDiscoveryItem != null ||
        _chapterChests.isNotEmpty ||
        _claimedMysteries.isNotEmpty)
      'journey': {
        'clears': _journeyClears,
        if (_pendingDiscoveries.isNotEmpty)
          'pending': {
            for (final entry in _pendingDiscoveries.entries)
              '${entry.key}': entry.value,
          },
        if (_upcomingDiscoveryItem case final upcoming?) 'upcoming': upcoming,
        if (_chapterChests.isNotEmpty)
          if (_usePages)
            'chapterChestsBits': _chapterChests.bits
          else
            'chapterChests': pendingChapterChests,
        if (_claimedMysteries.isNotEmpty)
          if (_usePages)
            'claimedMysteriesBits': _claimedMysteries.bits
          else
            'claimedMysteries': _claimedMysteries.toList()..sort(),
      },
    'levelOneDemoSeen': _levelOneDemoSeen,
    'mechanicTutorials': _tutorialStatus,
    'nativeAchievements': _achievements.toJson(),
    if (_pendingCrate case final crate?)
      'pendingCrate': {
        'id': crate.id,
        'free': crate.reward.free,
        'enhanced': crate.reward.enhanced,
        'hints': crate.reward.hints,
      },
    'progression': progression.toJson(),
    'economyActivity': activity.toJson(),
    'progressionBoot': _bootTime()?.boot,
    'playStreak': streak.toJson(),
    'freezeSerial': _freezeSerial,
    'hintBalance': _hintBalance,
    'hintPurchaseSerial': _hintPurchaseSerial,
    'hintAdDays': _hintAdDays,
    'coinAdDays': _coinAdDays,
    'boostAdDays': _boostAdDays,
    'hintEvents': _hintEvents.toList(),
    'attack': attack?.toJson(),
    'attackMinutes': _attackMinutes,
    'rankedDay': _rankedDay,
    'rankedTime': _rankedTime,
    'dailyFormat': 1,
    'legacyDaily': _legacyDaily,
    'fortune': {
      if (_lastFreeFortune case final stamp?) ...{
        'boot': stamp.boot,
        'at': stamp.milliseconds,
      },
      if (_pendingFortune case final pending?)
        'pending': {
          'id': pending.id,
          'prize': pending.prize.id,
          'coins': pending.prize.coins,
        },
    },
    'archivedCoins': _wallet.archivedCoins,
    if (_lastAutomaticAd case final stamp?)
      'lastAutomaticAd': {
        'boot': stamp.boot,
        'milliseconds': stamp.milliseconds,
      },
    'attackHistory': [for (final run in attackHistory) run.toJson()],
    for (final (key, product) in _permanentKeys)
      key: _permanent.contains(product),
    'preferences': _prefs.toJson(),
    'ledger': _wallet.toJson(),
    'ownedThemes': [for (final theme in _owned) theme.name],
    'ownedTips': [for (final tip in _ownedTips) tip.name],
    'equippedTip': _equippedTip.name,
    'playMilliseconds': _playMilliseconds,
    'highestUnlocked': _highestUnlocked,
    'attempts': _attempts,
    'results': {
      if (!_paged && _wallet.archive.isEmpty)
        for (final level in _legacyLevels)
          'levels/$level': _legacyResult(level),
      for (final entry in _results.entries)
        entry.key: {
          if (_legacyOnly.contains(entry.key)) 'legacy': true,
          'milliseconds': entry.value.milliseconds,
          'hints': entry.value.hints,
          'unassisted': entry.value.unassisted,
        },
    },
  };

  /// Adopts ownership shown by Google Play. Permanent entitlements follow the
  /// store's record rather than the cloud save, so a refund removes them.
  void reconcileOwnedProducts(Set<String> owned) {
    final next = owned.intersection(entitlementProducts);
    final changed =
        next.length != _permanent.length || !_permanent.containsAll(next);
    if (!changed) return;
    _permanent
      ..clear()
      ..addAll(next);
    // Cosmetics bought one by one stay owned. Only a selection that is no
    // longer accessible falls back to a safe default.
    if (!ownsTheme(_prefs.theme)) _prefs.theme = PathwiseTheme.field;
    notifyListeners();
    unawaited(flush());
  }

  @override
  void dispose() {
    _disposed = true;
    _puzzles.retain(const []);
    connectivity?.removeListener(_onConnectivityChanged);
    _syncSubscription?.cancel();
    _tick?.cancel();
    _saveTimer?.cancel();
    _attackTicker?.cancel();
    attackRemaining.dispose();
    _crateTimer?.cancel();
    elapsed.dispose();
    haptic.dispose();
    super.dispose();
  }
}
