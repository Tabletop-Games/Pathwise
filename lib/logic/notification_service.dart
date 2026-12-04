import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/notification_preferences.dart';

enum NotificationCategory { daily, streak, invite, wheel, boost, content }

final class ScheduledNotificationInfo {
  const ScheduledNotificationInfo({
    required this.id,
    required this.category,
    required this.channel,
    required this.title,
    required this.body,
    required this.scheduledAt,
    this.isTest = false,
  });

  final int id;
  final NotificationCategory category;
  final String channel;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final bool isTest;
}

abstract interface class NotificationBackend {
  Future<bool> canPostNotifications();
  Future<bool> requestPermission();
  Future<void> openNotificationSettings();
  Future<void> schedule({
    required int id,
    required String channel,
    required String title,
    required String body,
    required String category,
    required int triggerAtMillis,
  });
  Future<void> showNow({
    required int id,
    required String channel,
    required String title,
    required String body,
    required String category,
  });
  Future<void> cancel(int id);
  Future<void> cancelAll();
  Future<String?> consumeInitialTap();
  void setTapHandler(void Function(String category)? onTap);
}

final class PlatformNotificationBackend implements NotificationBackend {
  static const _channel = MethodChannel(
    'com.shenmareparas.pathwise/notifications',
  );
  final bool _supported = !kIsWeb && Platform.isAndroid;

  @override
  Future<bool> canPostNotifications() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('canPost') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openNotificationSettings() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('openSettings');
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Ignore.
    }
  }

  @override
  Future<void> schedule({
    required int id,
    required String channel,
    required String title,
    required String body,
    required String category,
    required int triggerAtMillis,
  }) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('schedule', {
        'id': id,
        'channel': channel,
        'title': title,
        'body': body,
        'category': category,
        'triggerAt': triggerAtMillis,
      });
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Ignore.
    }
  }

  @override
  Future<void> showNow({
    required int id,
    required String channel,
    required String title,
    required String body,
    required String category,
  }) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('showNow', {
        'id': id,
        'channel': channel,
        'title': title,
        'body': body,
        'category': category,
      });
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Ignore.
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('cancel', {'id': id});
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Ignore.
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('cancelAll');
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Ignore.
    }
  }

  @override
  Future<String?> consumeInitialTap() async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<String>('consumeInitialTap');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  void setTapHandler(void Function(String category)? onTap) {
    if (!_supported) return;
    if (onTap == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationTap') {
        final category = call.arguments;
        if (category is String && category.isNotEmpty) {
          onTap(category);
        }
      }
    });
  }
}

/// Pure adaptive timing & reminder planning logic.
final class AdaptiveNotificationScheduler {
  const AdaptiveNotificationScheduler();

  static bool isQuietMinute(int minuteOfDay, int quietStart, int quietEnd) {
    if (quietStart == quietEnd) return false;
    if (quietStart < quietEnd) {
      return minuteOfDay >= quietStart && minuteOfDay < quietEnd;
    }
    return minuteOfDay >= quietStart || minuteOfDay < quietEnd;
  }

  /// Picks a preferred reminder time (minutes since midnight) from recent
  /// gameplay timestamps, respecting quiet hours and falling back to
  /// [prefs.preferredMinutes] when fewer than 3 qualifying sessions exist.
  int chooseReminderMinutes(NotificationPreferences prefs, DateTime targetDay) {
    var chosen = prefs.preferredMinutes;
    if (prefs.adaptiveTiming && prefs.activityTimestamps.length >= 3) {
      final isWeekend = targetDay.weekday >= DateTime.saturday;
      final times = [
        for (final ms in prefs.activityTimestamps)
          DateTime.fromMillisecondsSinceEpoch(ms),
      ];
      final daySpecific = times
          .where((dt) => (dt.weekday >= DateTime.saturday) == isWeekend)
          .toList();
      final pool = daySpecific.length >= 6 ? daySpecific : times;
      final buckets = List<double>.filled(24, 0.0);
      for (var i = 0; i < pool.length; i++) {
        // Recent sessions weigh more than older ones.
        final weight = 0.6 + 0.4 * ((i + 1) / pool.length);
        buckets[pool[i].hour] += weight;
      }
      var bestHour = prefs.preferredMinutes ~/ 60;
      var bestScore = -1.0;
      for (var h = 0; h < 24; h++) {
        final minute = h * 60;
        if (isQuietMinute(
          minute,
          prefs.quietStartMinutes,
          prefs.quietEndMinutes,
        )) {
          continue;
        }
        if (buckets[h] > bestScore) {
          bestScore = buckets[h];
          bestHour = h;
        }
      }
      if (bestScore > 0) {
        // Remind ~15 minutes before the player's usual peak hour.
        chosen = (bestHour * 60 - 15) % (24 * 60);
        if (chosen < 0) chosen += 24 * 60;
      }
    }

    if (isQuietMinute(chosen, prefs.quietStartMinutes, prefs.quietEndMinutes)) {
      // Shift cleanly to the end of quiet hours.
      chosen = prefs.quietEndMinutes;
    }
    return chosen;
  }

  List<ScheduledNotificationInfo> plan({
    required NotificationPreferences prefs,
    required DateTime now,
    required bool dailySolvedToday,
    required int currentStreak,
    required bool streakQualifiedToday,
    required bool streakProtectedToday,
    required bool inGameplay,
    bool streakRecoverable = false,
    DateTime? wheelReadyAt,
    DateTime? boostEndsAt,
    bool freezeUsed = false,
    bool streakMilestone = false,
    ({DateTime observed, int puzzles})? content,
  }) {
    if (!prefs.enabled) return const [];

    final planned = <ScheduledNotificationInfo>[];
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);

    // Decide primary day for daily/streak reminder: today if not yet solved
    // and target time hasn't passed, otherwise tomorrow.
    final todayMinutes = chooseReminderMinutes(prefs, today);
    final todayCandidate = DateTime(
      today.year,
      today.month,
      today.day,
      todayMinutes ~/ 60,
      todayMinutes % 60,
    );
    final canScheduleToday =
        !inGameplay &&
        todayCandidate.isAfter(now.add(const Duration(minutes: 5)));

    void reward(
      int id,
      NotificationCategory category,
      DateTime? target,
      String title,
      String body,
    ) {
      if (!prefs.rewardReminder || target == null || !target.isAfter(now))
        return;
      final minute = target.hour * 60 + target.minute;
      final at =
          isQuietMinute(minute, prefs.quietStartMinutes, prefs.quietEndMinutes)
          ? DateTime(
              target.year,
              target.month,
              target.day +
                  (minute >= prefs.quietStartMinutes &&
                          prefs.quietStartMinutes > prefs.quietEndMinutes
                      ? 1
                      : 0),
              prefs.quietEndMinutes ~/ 60,
              prefs.quietEndMinutes % 60,
            )
          : target;
      planned.add(
        ScheduledNotificationInfo(
          id: id,
          category: category,
          channel: NotificationService.channelRewards,
          title: title,
          body: body,
          scheduledAt: at,
        ),
      );
    }

    reward(
      NotificationService.wheelId,
      NotificationCategory.wheel,
      wheelReadyAt,
      'Feeling lucky?',
      'Your free Fortune Wheel spin is ready.',
    );
    reward(
      NotificationService.boostId,
      NotificationCategory.boost,
      boostEndsAt,
      'Boost complete',
      'Your coin multiplier has ended.',
    );

    if (canScheduleToday &&
        prefs.streakReminder &&
        (freezeUsed || streakMilestone)) {
      planned.add(
        ScheduledNotificationInfo(
          id: NotificationService.streakEventId,
          category: NotificationCategory.streak,
          channel: NotificationService.channelStreak,
          title: streakMilestone
              ? '$currentStreak days on the path!'
              : 'Your streak is safe',
          body: streakMilestone
              ? 'You reached a new Daily Challenge milestone.'
              : 'A Streak Freeze protected your progress yesterday.',
          scheduledAt: todayCandidate,
        ),
      );
    }

    if (prefs.contentReminder && content != null) {
      final at = DateTime(
        content.observed.year,
        content.observed.month,
        content.observed.day + 1,
        12,
      );
      if (at.isAfter(now) &&
          !isQuietMinute(720, prefs.quietStartMinutes, prefs.quietEndMinutes)) {
        planned.add(
          ScheduledNotificationInfo(
            id: NotificationService.contentId,
            category: NotificationCategory.content,
            channel: NotificationService.channelContent,
            title: 'More puzzles on your Journey',
            body:
                '${content.puzzles} new campaign puzzles are installed and ready to play.',
            scheduledAt: at,
          ),
        );
      }
    }

    // 1. Streak reminder (only when a streak genuinely exists and is not yet
    //    qualified or freeze-protected today).
    final streakAtRiskToday =
        prefs.streakReminder &&
        (currentStreak > 0 || streakRecoverable) &&
        !streakQualifiedToday &&
        !streakProtectedToday;

    if (streakAtRiskToday && canScheduleToday) {
      planned.insert(
        0,
        ScheduledNotificationInfo(
          id: NotificationService.streakId,
          category: NotificationCategory.streak,
          channel: NotificationService.channelStreak,
          title: streakRecoverable
              ? 'Your streak can still be recovered'
              : 'Keep your $currentStreak-day streak going',
          body: streakRecoverable
              ? 'Open Daily Streak to see the challenges you can replay.'
              : 'Finish today’s Daily Challenge to keep your streak.',
          scheduledAt: todayCandidate,
        ),
      );
      return _capDaily(planned);
    }

    // 2. Daily challenge reminder (suppressed for today when already solved).
    if (prefs.dailyReminder) {
      final targetDay = (!dailySolvedToday && canScheduleToday)
          ? today
          : tomorrow;
      final mins = chooseReminderMinutes(prefs, targetDay);
      final at = DateTime(
        targetDay.year,
        targetDay.month,
        targetDay.day,
        mins ~/ 60,
        mins % 60,
      );
      final morning = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 9);
      if (at.isAfter(morning) &&
          !isQuietMinute(540, prefs.quietStartMinutes, prefs.quietEndMinutes)) {
        planned.add(
          ScheduledNotificationInfo(
            id: NotificationService.dailyAvailableId,
            category: NotificationCategory.daily,
            channel: NotificationService.channelDaily,
            title: 'Your daily adventure awaits',
            body: 'Three new puzzles are ready in Daily Challenge.',
            scheduledAt: morning,
          ),
        );
      }
      planned.insert(
        0,
        ScheduledNotificationInfo(
          id: NotificationService.dailyId,
          category: NotificationCategory.daily,
          channel: NotificationService.channelDaily,
          title: 'Daily Challenge',
          body: 'A new challenge is ready. Can you solve it today?',
          scheduledAt: at,
        ),
      );
    }

    // Offer an occasional return reminder after the player's last session.
    if (prefs.inviteReminder && prefs.activityTimestamps.isNotEmpty) {
      final last = DateTime.fromMillisecondsSinceEpoch(
        prefs.activityTimestamps.last,
      );
      final inviteDay = DateTime(last.year, last.month, last.day + 3);
      final mins = chooseReminderMinutes(prefs, inviteDay);
      final at = DateTime(
        inviteDay.year,
        inviteDay.month,
        inviteDay.day,
        mins ~/ 60,
        mins % 60,
      );
      if (at.isAfter(now)) {
        const messages = [
          'Ready for a quick puzzle?',
          'Take a short break with a new puzzle.',
          'Your next Pathwise puzzle is waiting.',
        ];
        planned.add(
          ScheduledNotificationInfo(
            id: NotificationService.inviteId,
            category: NotificationCategory.invite,
            channel: NotificationService.channelInvites,
            title: 'Pick up your journey',
            body: messages[(inviteDay.day + inviteDay.month) % messages.length],
            scheduledAt: at,
          ),
        );
      }
    }

    return _capDaily(planned);
  }

  List<ScheduledNotificationInfo> _capDaily(
    List<ScheduledNotificationInfo> planned,
  ) {
    final countByDate = <(int, int, int), int>{};
    return planned.where((item) {
      final date = item.scheduledAt;
      final day = (date.year, date.month, date.day);
      final count = countByDate[day] ?? 0;
      if (count >= 2) return false;
      countByDate[day] = count + 1;
      return true;
    }).toList();
  }
}

/// Offline-first local notification coordinator.
class NotificationService extends ChangeNotifier {
  NotificationService({
    NotificationBackend? backend,
    AdaptiveNotificationScheduler? scheduler,
    DateTime Function()? now,
  }) : _backend = backend ?? PlatformNotificationBackend(),
       _scheduler = scheduler ?? const AdaptiveNotificationScheduler(),
       _now = now ?? DateTime.now;

  static const int dailyId = 1001;
  static const int streakId = 1002;
  static const int inviteId = 1003;
  static const int wheelId = 1004;
  static const int boostId = 1005;
  static const int contentId = 1006;
  static const int streakEventId = 1007;
  static const int dailyAvailableId = 1008;

  static const int testDailyId = 2001;
  static const int testStreakId = 2002;
  static const int testInviteId = 2003;
  static const int testDelayedId = 2004;

  static const String channelDaily = 'pathwise_daily';
  static const String channelStreak = 'pathwise_streak';
  static const String channelContent = 'pathwise_content';
  static const String channelRewards = 'pathwise_rewards';
  static const String channelInvites = 'pathwise_invites';

  final NotificationBackend _backend;
  final AdaptiveNotificationScheduler _scheduler;
  final DateTime Function() _now;

  List<ScheduledNotificationInfo> _scheduled = const [];
  List<ScheduledNotificationInfo> get scheduled =>
      List.unmodifiable(_scheduled);
  bool _permissionGranted = false;
  bool get permissionGranted => _permissionGranted;
  String? _lastHandledTapSignature;

  void attachTapHandler(void Function(NotificationCategory category) onTap) {
    _backend.setTapHandler((raw) {
      final category = _parseCategory(raw);
      if (category != null) onTap(category);
    });
    unawaited(
      _backend.consumeInitialTap().then((raw) {
        if (raw == null) return;
        final sig = '$raw:${_now().millisecondsSinceEpoch ~/ 1000}';
        if (_lastHandledTapSignature == sig) return;
        _lastHandledTapSignature = sig;
        final category = _parseCategory(raw);
        if (category != null) onTap(category);
      }),
    );
  }

  static NotificationCategory? _parseCategory(String raw) => switch (raw) {
    'daily' => NotificationCategory.daily,
    'streak' => NotificationCategory.streak,
    'invite' => NotificationCategory.invite,
    'wheel' => NotificationCategory.wheel,
    'boost' => NotificationCategory.boost,
    'content' => NotificationCategory.content,
    _ => null,
  };

  Future<bool> refreshPermission() async {
    _permissionGranted = await _backend.canPostNotifications();
    notifyListeners();
    return _permissionGranted;
  }

  Future<bool> requestPermission() async {
    _permissionGranted = await _backend.requestPermission();
    notifyListeners();
    return _permissionGranted;
  }

  Future<void> openSystemSettings() => _backend.openNotificationSettings();

  int adaptiveMinutesFor(NotificationPreferences prefs, [DateTime? day]) =>
      _scheduler.chooseReminderMinutes(prefs, day ?? _now());

  Future<void> syncSchedule({
    required NotificationPreferences prefs,
    required bool dailySolvedToday,
    required int currentStreak,
    required bool streakQualifiedToday,
    required bool streakProtectedToday,
    required bool inGameplay,
    bool streakRecoverable = false,
    DateTime? wheelReadyAt,
    DateTime? boostEndsAt,
    bool freezeUsed = false,
    bool streakMilestone = false,
    ({DateTime observed, int puzzles})? content,
  }) async {
    _permissionGranted = await _backend.canPostNotifications();
    final planned = _permissionGranted
        ? _scheduler.plan(
            prefs: prefs,
            now: _now(),
            dailySolvedToday: dailySolvedToday,
            currentStreak: currentStreak,
            streakQualifiedToday: streakQualifiedToday,
            streakProtectedToday: streakProtectedToday,
            inGameplay: inGameplay,
            streakRecoverable: streakRecoverable,
            wheelReadyAt: wheelReadyAt,
            boostEndsAt: boostEndsAt,
            freezeUsed: freezeUsed,
            streakMilestone: streakMilestone,
            content: content,
          )
        : const <ScheduledNotificationInfo>[];

    final activeIds = {for (final item in planned) item.id};
    for (final id in const [
      dailyId,
      streakId,
      inviteId,
      wheelId,
      boostId,
      contentId,
      streakEventId,
      dailyAvailableId,
    ]) {
      if (!activeIds.contains(id)) {
        await _backend.cancel(id);
      }
    }
    for (final item in planned) {
      await _backend.schedule(
        id: item.id,
        channel: item.channel,
        title: item.title,
        body: item.body,
        category: item.category.name,
        triggerAtMillis: item.scheduledAt.millisecondsSinceEpoch,
      );
    }
    _scheduled = planned;
    notifyListeners();
  }

  Future<void> sendTestNow(NotificationCategory category) async {
    final (id, channel, title, body) = _testPayload(category);
    await _backend.showNow(
      id: id,
      channel: channel,
      title: title,
      body: body,
      category: category.name,
    );
  }

  Future<void> scheduleTestDelayed(
    NotificationCategory category, {
    Duration delay = const Duration(seconds: 5),
  }) async {
    final (_, channel, title, body) = _testPayload(category);
    final at = _now().add(delay);
    await _backend.schedule(
      id: testDelayedId,
      channel: channel,
      title: '$title (Scheduled Test)',
      body: body,
      category: category.name,
      triggerAtMillis: at.millisecondsSinceEpoch,
    );
  }

  Future<void> cancelTestNotifications() async {
    for (final id in const [
      testDailyId,
      testStreakId,
      testInviteId,
      testDelayedId,
      2005,
      2006,
      2007,
    ]) {
      await _backend.cancel(id);
    }
  }

  static (int, String, String, String) _testPayload(
    NotificationCategory category,
  ) => switch (category) {
    NotificationCategory.daily => (
      testDailyId,
      channelDaily,
      'Daily Challenge (Test)',
      'A new challenge is ready. Can you solve it today?',
    ),
    NotificationCategory.streak => (
      testStreakId,
      channelStreak,
      'Keep your streak going (Test)',
      'Finish today’s Daily Challenge to keep your streak.',
    ),
    NotificationCategory.wheel => (
      2005,
      channelRewards,
      'Free spin (Test)',
      'Your free Fortune Wheel spin is ready.',
    ),
    NotificationCategory.boost => (
      2006,
      channelRewards,
      'Boost complete (Test)',
      'Your coin multiplier has ended.',
    ),
    NotificationCategory.content => (
      2007,
      channelContent,
      'New campaign puzzles (Test)',
      'More puzzles are ready on your Journey.',
    ),
    NotificationCategory.invite => (
      testInviteId,
      channelInvites,
      'Pathwise (Test)',
      'Ready for a quick puzzle?',
    ),
  };

  @override
  void dispose() {
    _backend.setTapHandler(null);
    super.dispose();
  }
}
