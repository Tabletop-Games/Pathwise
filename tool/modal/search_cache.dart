import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';

import '../catalogue/production/candidate.dart';
import '../catalogue/production/pool.dart';

/// Private worker results from the same source snapshot. Only the coordinator
/// may commit a winner. Conflicts continue through the original solver.
final class SearchCache implements CandidateRunner {
  SearchCache(this.local, File file, String engine, List<int> levels) {
    final lines = file.readAsLinesSync();
    if (lines.isEmpty || lines.first != engine) {
      throw const FormatException('Different search engine');
    }
    for (final line in lines.skip(1)) {
      final row = jsonDecode(line);
      if (row case [
        final int level,
        final List<dynamic> failures,
        final String encoded,
        final int elapsed,
      ]) {
        if (_prefix.containsKey(level) || failures.length > maxCandidate) {
          throw FormatException('Invalid candidate prefix for $level');
        }
        final bytes = base64Decode(encoded);
        final decoded = decodeLevel(bytes);
        final base = campaignSpec(level);
        if (decoded.candidate != failures.length ||
            decoded.board.puzzle.size != base.size ||
            decoded.board.profile?.band != base.band) {
          throw FormatException('Invalid winner for $level');
        }
        _winners[level] = CandidateOutcome(
          level: level,
          candidate: failures.length,
          reasons: const [],
          milliseconds: elapsed,
          rejections: const {},
          record: bytes,
          canonical: hashText(canonicalBoard(decoded.board.puzzle)),
        );
        _prefix[level] = [
          for (final entry in failures)
            switch (entry) {
              [final String reason, final bool cheap, final int ms] => (
                reason,
                cheap,
                ms,
              ),
              _ => throw FormatException('Invalid rejection for $level'),
            },
        ];
      } else {
        throw const FormatException('Invalid search result');
      }
    }
    if (_prefix.length != levels.length || !levels.every(_prefix.containsKey)) {
      throw const FormatException('Missing levels in search results');
    }
  }

  final CandidateRunner local;
  final _winners = <int, CandidateOutcome>{};
  final _prefix = <int, List<(String, bool, int)>>{};

  @override
  int get capacity => local.capacity;

  @override
  Future<CandidateOutcome> run(int level, int candidate) {
    final failures = _prefix[level]!;
    if (candidate == failures.length) return Future.value(_winners[level]!);
    if (candidate > failures.length) return local.run(level, candidate);
    final (reason, cheap, ms) = failures[candidate];
    return Future.value(
      CandidateOutcome(
        level: level,
        candidate: candidate,
        reasons: [reason],
        milliseconds: ms,
        cheap: cheap,
        rejections: {reason: 1},
      ),
    );
  }

  @override
  Future<void> close() => local.close();
}
