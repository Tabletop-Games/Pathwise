import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Ed25519 (RFC 8032) signatures in plain Dart.
///
/// The app and the tools share this code so a manifest signed on the
/// production machine verifies on the phone without a native dependency. It
/// follows the RFC's reference algorithm with BigInt arithmetic. It is not
/// constant time, which does not matter here: the app only verifies public
/// data, and the private key never leaves the machine that signs.
final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
final BigInt _q =
    (BigInt.one << 252) +
    BigInt.parse('27742317777372353535851937790883648493');
final BigInt _d = (-BigInt.from(121665) * _inv(BigInt.from(121666))) % _p;
final BigInt _sqrtMinusOne = BigInt.two.modPow(
  (_p - BigInt.one) ~/ BigInt.from(4),
  _p,
);

BigInt _inv(BigInt x) => x.modPow(_p - BigInt.two, _p);

typedef _Point = (BigInt, BigInt, BigInt, BigInt);

final _Point _neutral = (BigInt.zero, BigInt.one, BigInt.one, BigInt.zero);

_Point _add(_Point a, _Point b) {
  final aa = ((a.$2 - a.$1) * (b.$2 - b.$1)) % _p;
  final bb = ((a.$2 + a.$1) * (b.$2 + b.$1)) % _p;
  final cc = (BigInt.two * a.$4 * b.$4 * _d) % _p;
  final dd = (BigInt.two * a.$3 * b.$3) % _p;
  final e = bb - aa;
  final f = dd - cc;
  final g = dd + cc;
  final h = bb + aa;
  return ((e * f) % _p, (g * h) % _p, (f * g) % _p, (e * h) % _p);
}

_Point _multiply(BigInt scalar, _Point point) {
  var result = _neutral;
  var addend = point;
  var s = scalar;
  while (s > BigInt.zero) {
    if (s.isOdd) result = _add(result, addend);
    addend = _add(addend, addend);
    s >>= 1;
  }
  return result;
}

bool _equal(_Point a, _Point b) =>
    (a.$1 * b.$3 - b.$1 * a.$3) % _p == BigInt.zero &&
    (a.$2 * b.$3 - b.$2 * a.$3) % _p == BigInt.zero;

BigInt? _recoverX(BigInt y, int sign) {
  if (y >= _p) return null;
  final x2 = ((y * y - BigInt.one) * _inv(_d * y * y + BigInt.one)) % _p;
  if (x2 == BigInt.zero) return sign == 1 ? null : BigInt.zero;
  var x = x2.modPow((_p + BigInt.from(3)) ~/ BigInt.from(8), _p);
  if ((x * x - x2) % _p != BigInt.zero) x = (x * _sqrtMinusOne) % _p;
  if ((x * x - x2) % _p != BigInt.zero) return null;
  if ((x.isOdd ? 1 : 0) != sign) x = _p - x;
  return x;
}

final _Point _base = () {
  final y = (BigInt.from(4) * _inv(BigInt.from(5))) % _p;
  final x = _recoverX(y, 0)!;
  return (x, y, BigInt.one, (x * y) % _p);
}();

BigInt _fromLittleEndian(List<int> bytes) {
  var value = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    value = (value << 8) | BigInt.from(bytes[i]);
  }
  return value;
}

Uint8List _toLittleEndian(BigInt value, int length) {
  final out = Uint8List(length);
  var rest = value;
  final mask = BigInt.from(255);
  for (var i = 0; i < length; i++) {
    out[i] = (rest & mask).toInt();
    rest >>= 8;
  }
  return out;
}

Uint8List _compress(_Point point) {
  final zInverse = _inv(point.$3);
  final x = (point.$1 * zInverse) % _p;
  final y = (point.$2 * zInverse) % _p;
  return _toLittleEndian(y | ((x & BigInt.one) << 255), 32);
}

_Point? _decompress(List<int> bytes) {
  if (bytes.length != 32) return null;
  var y = _fromLittleEndian(bytes);
  final sign = (y >> 255).toInt();
  y &= (BigInt.one << 255) - BigInt.one;
  final x = _recoverX(y, sign);
  if (x == null) return null;
  return (x, y, BigInt.one, (x * y) % _p);
}

BigInt _hashModQ(List<int> data) =>
    _fromLittleEndian(sha512.convert(data).bytes) % _q;

(BigInt, Uint8List) _expand(List<int> seed) {
  if (seed.length != 32) {
    throw ArgumentError.value(seed.length, 'seed', 'must be 32 bytes');
  }
  final h = sha512.convert(seed).bytes;
  var a = _fromLittleEndian(h.sublist(0, 32));
  a &= (BigInt.one << 254) - BigInt.from(8);
  a |= BigInt.one << 254;
  return (a, Uint8List.fromList(h.sublist(32)));
}

/// The 32-byte public key for a 32-byte secret seed.
Uint8List ed25519PublicKey(List<int> seed) {
  final (a, _) = _expand(seed);
  return _compress(_multiply(a, _base));
}

/// A 64-byte signature of [message] by the secret [seed].
Uint8List ed25519Sign(List<int> seed, List<int> message) {
  final (a, prefix) = _expand(seed);
  final publicKey = _compress(_multiply(a, _base));
  final r = _hashModQ([...prefix, ...message]);
  final rPoint = _compress(_multiply(r, _base));
  final h = _hashModQ([...rPoint, ...publicKey, ...message]);
  final s = (r + h * a) % _q;
  return Uint8List.fromList([...rPoint, ..._toLittleEndian(s, 32)]);
}

/// Whether [signature] is a valid signature of [message] by [publicKey].
/// Malformed keys and signatures return false rather than throwing.
bool ed25519Verify(
  List<int> publicKey,
  List<int> message,
  List<int> signature,
) {
  if (publicKey.length != 32 || signature.length != 64) return false;
  final a = _decompress(publicKey);
  if (a == null) return false;
  final rBytes = signature.sublist(0, 32);
  final r = _decompress(rBytes);
  if (r == null) return false;
  final s = _fromLittleEndian(signature.sublist(32));
  if (s >= _q) return false;
  final h = _hashModQ([...rBytes, ...publicKey, ...message]);
  final left = _multiply(s, _base);
  final right = _add(r, _multiply(h, a));
  return _equal(left, right);
}
