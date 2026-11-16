import 'dart:math';

/// Generates a temporary password that satisfies the server's rules (8+
/// chars, upper, lower, digit, no spaces). Look-alike characters (0/O,
/// 1/l/I) are left out so it can be read out or typed without mistakes.
abstract final class PasswordGenerator {
  static const _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _lower = 'abcdefghijkmnopqrstuvwxyz';
  static const _digits = '23456789';

  static String generate({int length = 12}) {
    final random = Random.secure();
    final all = _upper + _lower + _digits;
    final size = max(length, 8);

    String pick(String chars) => chars[random.nextInt(chars.length)];

    final chars = <String>[pick(_upper), pick(_lower), pick(_digits)];

    while (chars.length < size) {
      chars.add(pick(all));
    }

    chars.shuffle(random);

    return chars.join();
  }
}
