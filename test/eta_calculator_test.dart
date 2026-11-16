import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:capstone_web/utils/eta_calculator.dart';

void main() {
  group('EtaEstimate labels', () {
    EtaEstimate e(double meters, int seconds) =>
        EtaEstimate(distanceMeters: meters, duration: Duration(seconds: seconds));

    test('distance shows metres under 1 km and km with one decimal above', () {
      expect(e(350, 100).distanceLabel, '350 m');
      expect(e(999.4, 100).distanceLabel, '999 m');
      expect(e(1400, 100).distanceLabel, '1.4 km');
      expect(e(12340, 100).distanceLabel, '12.3 km');
    });

    test('duration labels', () {
      expect(e(20, 5).durationLabel, 'Arriving now');
      expect(e(100, 30).durationLabel, 'Less than 1 min');
      expect(e(2000, 240).durationLabel, '~4 min');
      expect(e(40000, 4500).durationLabel, '~1h 15m');
    });

    test('59.6 minutes rolls over to hours instead of reading ~60 min', () {
      expect(e(40000, 3576).durationLabel, '~1h 0m');
    });

    test('arriving is decided by the 50 m threshold', () {
      expect(e(49.9, 10).isArriving, isTrue);
      expect(e(50, 10).isArriving, isFalse);
    });
  });

  group('EtaCalculator.estimate', () {
    test('same position is arriving', () {
      const p = LatLng(15.1621588, 120.5939954);
      final eta = EtaCalculator.estimate(p, p);

      expect(eta.distanceMeters, 0);
      expect(eta.isArriving, isTrue);
      expect(eta.durationLabel, 'Arriving now');
    });

    test('0.01 degrees of latitude is about 1.1 km, x1.4 for roads', () {
      final eta = EtaCalculator.estimate(
        const LatLng(15.00, 120.0),
        const LatLng(15.01, 120.0),
      );

      // ~1112 m straight -> ~1557 m by road at 30 km/h -> ~187 s.
      expect(eta.distanceMeters, closeTo(1557, 20));
      expect(eta.duration.inSeconds, closeTo(187, 5));
      expect(eta.distanceLabel, '1.6 km');
      expect(eta.durationLabel, '~3 min');
    });

    test('is symmetric', () {
      const a = LatLng(15.1621588, 120.5939954);
      const b = LatLng(15.1700000, 120.6000000);

      expect(
        EtaCalculator.estimate(a, b).distanceMeters,
        closeTo(EtaCalculator.estimate(b, a).distanceMeters, 0.001),
      );
    });
  });
}
