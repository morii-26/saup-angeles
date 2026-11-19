/// The sign-in lockout rules the browser can apply by itself, plus the text
/// shown while locked.
///
/// The real counters live on the server (functions/login_guard.js). This
/// local copy is only the fallback for when the server cannot be reached, so
/// guessing is still slowed down. Keep [localLockSeconds] in step with the
/// `pair` rule in functions/login_guard_logic.js.
library;

const int kLoginFreeAttempts = 5;
const int kLoginBaseLockSeconds = 30;
const int kLoginMaxLockSeconds = 15 * 60;

/// Seconds the next try must wait after [failures] failures in a row:
/// nothing for the first four, 30 s on the fifth, then doubling up to 15 min.
int localLockSeconds(int failures) {
  if (failures < kLoginFreeAttempts) return 0;

  final doublings = (failures - kLoginFreeAttempts).clamp(0, 20).toInt();
  final seconds = kLoginBaseLockSeconds * (1 << doublings);

  return seconds > kLoginMaxLockSeconds ? kLoginMaxLockSeconds : seconds;
}

/// "45 seconds", "1 minute", "5 minutes": rounds minutes up so the person
/// never retries early.
String waitLabel(int seconds) {
  if (seconds < 60) return '$seconds second${seconds == 1 ? '' : 's'}';

  final minutes = (seconds / 60).ceil();

  return '$minutes minute${minutes == 1 ? '' : 's'}';
}

/// "45s" or "1:30", for the countdown on the sign-in button.
String formatCountdown(int seconds) {
  if (seconds < 60) return '${seconds}s';

  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');

  return '$minutes:$rest';
}

/// Same words whoever (or whatever) was typed, so the message never hints at
/// whether an account exists.
String loginLockedMessage(int seconds) =>
    'Too many sign-in attempts. Please wait ${waitLabel(seconds)}, then try '
    'again.';
