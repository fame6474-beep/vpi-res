import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart cryptographic security utilities (FIPS 180-4 SHA-256,
/// salted password stretching, constant-time comparison, and policy checks).
class SecurityService {
  static final SecurityService _instance = SecurityService._internal();
  factory SecurityService() => _instance;
  SecurityService._internal();

  static const int _hashIterations = 2000;

  static const Set<String> _weakPasswords = {
    '123456',
    'password',
    'qwerty',
    '111111',
    '000000',
    'abc123',
    'admin',
  };

  static const Set<String> _weakPins = {
    '0000',
    '1234',
    '4321',
    '2580',
  };

  /// Generates a 16-byte random hex salt.
  String generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return _toHex(bytes);
  }

  /// Computes salted iterated SHA-256 (`sha256$<salt>$<digest>`).
  String hashSecret(String secret, {String? salt}) {
    final cleanSalt = salt ?? generateSalt();
    List<int> block = utf8.encode('$cleanSalt:$secret');
    for (int i = 0; i < _hashIterations; i++) {
      block = _sha256(block);
    }
    return 'sha256\$$cleanSalt\$${_toHex(block)}';
  }

  /// Verifies [candidate] against either a `sha256$<salt>$<hex>` hash
  /// or a legacy plaintext secret using constant-time byte comparison.
  bool verifySecret(String candidate, String stored) {
    if (stored.startsWith('sha256\$')) {
      final parts = stored.split('\$');
      if (parts.length != 3) return false;
      final recomputed = hashSecret(candidate, salt: parts[1]);
      return constantTimeEquals(recomputed, stored);
    }
    return constantTimeEquals(candidate, stored);
  }

  bool isHashed(String value) => value.startsWith('sha256\$');

  /// Computes single-pass FIPS 180-4 SHA-256 hex digest (for backup integrity checksums).
  String sha256Digest(String input) => _toHex(_sha256(utf8.encode(input)));

  bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    final maxLen = aBytes.length > bBytes.length ? aBytes.length : bBytes.length;
    int diff = aBytes.length ^ bBytes.length;
    for (int i = 0; i < maxLen; i++) {
      final ab = i < aBytes.length ? aBytes[i] : 0;
      final bb = i < bBytes.length ? bBytes[i] : 0;
      diff |= ab ^ bb;
    }
    return diff == 0;
  }

  /// Validates new password complexity (minimum 6 chars, non-trivial).
  String? validateStrongPassword(String password) {
    final trimmed = password.trim();
    if (trimmed.length < 6) {
      return 'Password must be at least 6 characters long.';
    }
    if (_weakPasswords.contains(trimmed.toLowerCase())) {
      return 'Password is too common. Choose a stronger password.';
    }
    final hasLetter = RegExp(r'[A-Za-z]').hasMatch(trimmed);
    final hasDigitOrSymbol = RegExp(r'[^A-Za-z]').hasMatch(trimmed);
    if (!hasLetter || !hasDigitOrSymbol) {
      return 'Password must contain at least one letter and one number or symbol.';
    }
    return null;
  }

  /// Validates 4-digit staff PINs against trivial sequences.
  String? validatePinStrength(String pin) {
    final trimmed = pin.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(trimmed)) {
      return 'PIN must be exactly 4 digits.';
    }
    if (_weakPins.contains(trimmed)) {
      return 'Choose a less predictable 4-digit PIN (avoid 0000 or 1234).';
    }
    return null;
  }

  // ---- Pure-Dart FIPS 180-4 SHA-256 Implementation ----
  static const List<int> _k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int x, int n) =>
      ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  static List<int> _sha256(List<int> input) {
    final msgLen = input.length;
    final bitLen = msgLen * 8;
    final paddedLen = ((msgLen + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLen);
    padded.setRange(0, msgLen, input);
    padded[msgLen] = 0x80;
    for (int i = 0; i < 8; i++) {
      padded[paddedLen - 1 - i] = (bitLen >>> (i * 8)) & 0xff;
    }

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (int offset = 0; offset < paddedLen; offset += 64) {
      for (int i = 0; i < 16; i++) {
        final j = offset + i * 4;
        w[i] = ((padded[j] << 24) |
                (padded[j + 1] << 16) |
                (padded[j + 2] << 8) |
                padded[j + 3]) &
            0xffffffff;
      }
      for (int i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (int i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final out = <int>[];
    for (final v in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      out.addAll([
        (v >>> 24) & 0xff,
        (v >>> 16) & 0xff,
        (v >>> 8) & 0xff,
        v & 0xff,
      ]);
    }
    return out;
  }

  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
