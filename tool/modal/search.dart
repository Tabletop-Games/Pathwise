import 'dart:convert';
import 'dart:io';

import 'package:pathwise/catalogue/record.dart';

import '../catalogue/identity.dart';
import '../catalogue/production/pool.dart';

Future<void> main(List<String> args) async {
  final first = int.parse(args[0]);
  final count = int.parse(args[1]);
  final workers = int.parse(args[2]);
  final prefix = <int, List<dynamic>>{};
  if (args.length > 3) {
    final lines = File(args[3]).readAsLinesSync();
    if (lines.first != engineIdentity().id) throw StateError('Wrong engine');
    for (final line in lines.skip(1)) {
      final row = jsonDecode(line) as List<dynamic>;
      final level = row.first as int;
      if (level >= first && level < first + count)
        prefix[level] = row[1] as List<dynamic>;
    }
  }
  final runner = await IsolateRunner.start(workers);
  var next = first;
  Future<void> search() async {
    while (next < first + count) {
      final level = next++;
      final rejected = prefix[level] ?? <dynamic>[];
      while (true) {
        if (rejected.length > maxCandidate)
          throw StateError('Unresolved level $level');
        final result = await runner.run(level, rejected.length);
        if (result.valid) {
          stdout.writeln(
            jsonEncode([
              level,
              rejected,
              base64Encode(result.record!),
              result.milliseconds,
            ]),
          );
          break;
        }
        if (result.primary == 'generation_error')
          throw StateError('Engine error at $level');
        rejected.add([result.primary, result.cheap, result.milliseconds]);
      }
    }
  }

  stdout.writeln(engineIdentity().id);
  try {
    await Future.wait(List.generate(workers * 2, (_) => search()));
  } finally {
    await runner.close();
  }
}
