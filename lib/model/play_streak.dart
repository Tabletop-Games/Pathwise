import 'game_state.dart';

class PlayStreak {
  PlayStreak(Map data)
    : count = data['count'] as int? ?? 0,
      longest = data['longest'] as int? ?? 0,
      freezes = data['freezes'] as int? ?? 0,
      first = data['first'] as String?,
      lastEarned = data['lastEarned'] as String?,
      checkedThrough = data['checkedThrough'] as String?,
      days = Map<String, String>.from(data['days'] as Map? ?? {}),
      recoveryStart = data['recoveryStart'] as String?,
      recoveryCheckedThrough = data['recoveryCheckedThrough'] as String?,
      recoveryDeadline = data['recoveryDeadline'] as String?,
      recoveryCompleted = List<String>.from(
        data['recoveryCompleted'] as List? ?? [],
      );

  int count, longest, freezes;
  String? first, lastEarned, checkedThrough;
  final Map<String, String> days;
  String? recoveryStart, recoveryCheckedThrough, recoveryDeadline;
  final List<String> recoveryCompleted;

  String? recoveryNext(String today) {
    final start = recoveryStart;
    if (start == null) return null;
    var date = calendarDate(start);
    final end = calendarDate(today);
    while (!date.isAfter(end)) {
      final key = dayKey(date);
      if (!recoveryCompleted.contains(key) && days[key] != 'protected')
        return key;
      date = date.add(const Duration(days: 1));
    }
    return null;
  }

  /// Records a recovery puzzle. The original streak returns only after today.
  List<String> completeRecovery(String day, String today) {
    if (recoveryNext(today) != day) return const [];
    recoveryCompleted.add(day);
    if (day != today) return const [];
    final recovered = List<String>.of(recoveryCompleted);
    recoveryStart = null;
    recoveryCheckedThrough = null;
    recoveryDeadline = null;
    recoveryCompleted.clear();
    for (final completed in recovered) {
      if (completed != today) days[completed] = 'recovered';
    }
    // The missed puzzles restore continuity, but only today advances the count.
    checkedThrough = dayKey(
      calendarDate(today).subtract(const Duration(days: 1)),
    );
    qualify(today);
    return recovered;
  }

  static DateTime calendarDate(String day) =>
      DateTime.parse('${day}T00:00:00Z');

  void reconcile(String today) {
    final pending = recoveryStart;
    if (pending != null) {
      var deadline = calendarDate(
        recoveryDeadline ??
            dayKey(calendarDate(pending).add(const Duration(days: 2))),
      );
      var cursor = calendarDate(recoveryCheckedThrough ?? pending)
          .add(const Duration(days: 1));
      final target = calendarDate(today);
      while (cursor.isBefore(target) && !cursor.isAfter(deadline)) {
        final day = dayKey(cursor);
        if (freezes > 0 &&
            !recoveryCompleted.contains(day) &&
            days[day] != 'protected') {
          freezes--;
          days[day] = 'protected';
          deadline = deadline.add(const Duration(days: 1));
        }
        recoveryCheckedThrough = day;
        cursor = cursor.add(const Duration(days: 1));
      }
      recoveryDeadline = dayKey(deadline);
      if (!target.isAfter(deadline)) return;
      recoveryStart = null;
      recoveryCheckedThrough = null;
      recoveryDeadline = null;
      recoveryCompleted.clear();
      count = 0;
      first = null;
    }
    final checked = checkedThrough;
    if (checked == null || checked.compareTo(today) >= 0) return;
    var cursor = calendarDate(checked).add(const Duration(days: 1));
    final target = calendarDate(today);
    while (cursor.isBefore(target) && count > 0) {
      if (freezes == 0) {
        final deadline = cursor.add(const Duration(days: 2));
        if (!target.isAfter(deadline)) {
          recoveryStart = dayKey(cursor);
          recoveryDeadline = dayKey(deadline);
          recoveryCheckedThrough = dayKey(
            target.subtract(const Duration(days: 1)),
          );
          return;
        }
        count = 0;
        first = null;
        break;
      }
      freezes--;
      days[dayKey(cursor)] = 'protected';
      checkedThrough = dayKey(cursor);
      cursor = cursor.add(const Duration(days: 1));
    }
    final yesterday = dayKey(target.subtract(const Duration(days: 1)));
    if (yesterday.compareTo(checked) > 0) checkedThrough = yesterday;
  }

  bool qualify(String today) {
    if (lastEarned case final last? when last.compareTo(today) >= 0) {
      return false;
    }
    if (checkedThrough case final checked? when checked.compareTo(today) >= 0) {
      return false;
    }
    reconcile(today);
    first ??= today;
    lastEarned = checkedThrough = today;
    days[today] = 'played';
    count++;
    if (count > longest) longest = count;
    final cutoff = dayKey(
      calendarDate(today).subtract(const Duration(days: 14)),
    );
    days.removeWhere((day, _) => day.compareTo(cutoff) < 0);
    return true;
  }

  Map<String, Object?> toJson() => {
    'count': count,
    'longest': longest,
    'freezes': freezes,
    'first': first,
    'lastEarned': lastEarned,
    'checkedThrough': checkedThrough,
    'days': days,
    'recoveryStart': recoveryStart,
    'recoveryCheckedThrough': recoveryCheckedThrough,
    'recoveryDeadline': recoveryDeadline,
    'recoveryCompleted': recoveryCompleted,
  };
}
