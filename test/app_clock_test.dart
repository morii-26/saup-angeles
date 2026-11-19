import 'package:capstone_web/services/clock/app_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final clock = AppClock.instance;

  setUp(() {
    clock.applySettings(const ClockSettings());
    clock.applyNetworkOffset(0);
  });

  tearDown(() {
    clock.applySettings(const ClockSettings());
    clock.applyNetworkOffset(0);
  });

  test('network mode follows real time', () {
    final diff = AppClock.now().difference(AppClock.realNow()).inSeconds.abs();

    expect(diff, lessThan(2));
  });

  test('a running custom clock keeps ticking from the chosen time', () {
    final target = DateTime(2030, 1, 15, 8, 30);
    final offset = target.millisecondsSinceEpoch -
        AppClock.realNow().millisecondsSinceEpoch;

    clock.applySettings(
      ClockSettings(mode: ClockMode.custom, customOffsetMs: offset),
    );

    final diff = AppClock.now().difference(target).inSeconds.abs();

    expect(diff, lessThan(2));
    expect(AppClock.realNow().year, isNot(2030));
  });

  test('a frozen custom clock stays stopped', () {
    final target = DateTime(2030, 1, 15, 8, 30);

    clock.applySettings(
      ClockSettings(
        mode: ClockMode.custom,
        frozenAtMs: target.millisecondsSinceEpoch,
      ),
    );

    expect(AppClock.now(), target);
  });

  test('resetting to default settings returns to real time', () {
    clock.applySettings(
      ClockSettings(
        mode: ClockMode.custom,
        frozenAtMs: DateTime(2030).millisecondsSinceEpoch,
      ),
    );
    clock.applySettings(const ClockSettings());

    expect(AppClock.now().year, AppClock.realNow().year);
  });

  test('ClockSettings round-trips through its Firestore map', () {
    const running = ClockSettings(mode: ClockMode.custom, customOffsetMs: 5000);
    const frozen = ClockSettings(mode: ClockMode.custom, frozenAtMs: 123456);

    expect(ClockSettings.fromMap(running.toMap()), running);
    expect(ClockSettings.fromMap(frozen.toMap()), frozen);
    expect(ClockSettings.fromMap(null), const ClockSettings());
    expect(ClockSettings.fromMap({'mode': 'bogus'}), const ClockSettings());
  });
}
