import 'dart:io';

import 'identity.dart';

/// Prints the hash of the engine sources, for building a validator that
/// carries its own identity. Run from the repository root.
void main() => stdout.write(sourceTreeHash(Directory('lib/logic')));
