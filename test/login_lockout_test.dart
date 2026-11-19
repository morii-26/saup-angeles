import 'package:capstone_web/services/auth/login_guard_service.dart';
import 'package:capstone_web/utils/login_lockout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('localLockSeconds (mirrors functions/login_guard_logic.js `pair`)', () {
    test('no lock for the first four failures', () {
      for (var n = 0; n < 5; n++) {
        expect(localLockSeconds(n), 0);
      }
    });

    test('30 s on the 5th failure, then doubling up to 15 minutes', () {
      expect(
        [5, 6, 7, 8, 9, 10, 11, 20].map(localLockSeconds).toList(),
        [30, 60, 120, 240, 480, 900, 900, 900],
      );
    });

    test('a huge count does not overflow', () {
      expect(localLockSeconds(1000000), 900);
    });
  });

  group('text', () {
    test('waitLabel rounds minutes up', () {
      expect(waitLabel(1), '1 second');
      expect(waitLabel(45), '45 seconds');
      expect(waitLabel(60), '1 minute');
      expect(waitLabel(61), '2 minutes');
      expect(waitLabel(900), '15 minutes');
    });

    test('formatCountdown', () {
      expect(formatCountdown(9), '9s');
      expect(formatCountdown(59), '59s');
      expect(formatCountdown(60), '1:00');
      expect(formatCountdown(125), '2:05');
    });

    test('the lock message names no account', () {
      final message = loginLockedMessage(30);

      expect(message, contains('30 seconds'));
      expect(message.toLowerCase(), isNot(contains('account')));
      expect(message.toLowerCase(), isNot(contains('password')));
    });
  });

  group('LoginGate.fromData', () {
    test('reads an allowed answer', () {
      final gate = LoginGate.fromData({'allowed': true, 'retryAfterSeconds': 0});

      expect(gate!.allowed, isTrue);
      expect(gate.retryAfterSeconds, 0);
    });

    test('reads a locked answer', () {
      final gate = LoginGate.fromData({'allowed': false, 'retryAfterSeconds': 90});

      expect(gate!.allowed, isFalse);
      expect(gate.retryAfterSeconds, 90);
    });

    test('clamps silly values and refuses a wrong shape', () {
      expect(
        LoginGate.fromData({'allowed': false, 'retryAfterSeconds': -5})!
            .retryAfterSeconds,
        0,
      );
      expect(
        LoginGate.fromData({'allowed': false, 'retryAfterSeconds': 1e12})!
            .retryAfterSeconds,
        86400,
      );
      expect(LoginGate.fromData(null), isNull);
      expect(LoginGate.fromData({'retryAfterSeconds': 5}), isNull);
      expect(LoginGate.fromData('nope'), isNull);
    });
  });
}
