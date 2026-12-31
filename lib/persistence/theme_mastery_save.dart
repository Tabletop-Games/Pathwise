const masteryVersion = 2;

/// Unversioned saves put scenery before tiles and split weather from light.
/// A new rank of one must never be read as the old scenery purchase.
Map<String, int> readMastery(Map data, String key) {
  final values = Map<String, int>.from(data[key] as Map? ?? {});
  if (data['themeMasteryVersion'] == masteryVersion) return values;
  return values.map(
    (name, rank) => MapEntry(name, switch (rank) {
      <= 0 => 0,
      1 || 2 => 2,
      _ => 3,
    }),
  );
}

/// Keep the chosen save's economy and look. Only permanent unlocks accumulate.
Map<String, dynamic> preserveMastery(
  Map<String, dynamic> chosen,
  Map<String, dynamic> other,
) {
  final data = chosen['progression'] as Map? ?? const {};
  final source = other['progression'] as Map? ?? const {};
  final ranks = readMastery(data, 'themeRanks');
  final styles = readMastery(data, 'themeStyles');
  var changed =
      ranks.isNotEmpty && data['themeMasteryVersion'] != masteryVersion;
  for (final entry in readMastery(source, 'themeRanks').entries) {
    final old = ranks[entry.key] ?? 0;
    if (entry.value <= old) continue;
    styles.putIfAbsent(entry.key, () => old);
    ranks[entry.key] = entry.value;
    changed = true;
  }
  if (!changed) return chosen;
  return {
    ...chosen,
    'progression': <String, dynamic>{
      ...data,
      'themeMasteryVersion': masteryVersion,
      'themeRanks': ranks,
      if (styles.isNotEmpty) 'themeStyles': styles,
    },
  };
}
