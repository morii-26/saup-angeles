import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/models/responder_location_model.dart';

void main() {
  group('ResponderLocationModel.tryFromValue', () {
    test('reads a full responderLocations node', () {
      final model = ResponderLocationModel.tryFromValue(
        {
          'latitude': 15.1621588,
          'longitude': 120.5939954,
          'reportID': 'AIvazNAkceYt2kIXBnRu',
          'responderID': 'cvfDGvUSPOP1PH1GtohGXtx94LA2',
          'updatedAt': '2026-10-10T14:38:47.237622',
          'userID': '5RfauaLTbthwdppoW2oe3160tEH3',
        },
        fallbackReportID: 'ignored',
      );

      expect(model, isNotNull);
      expect(model!.latitude, 15.1621588);
      expect(model.longitude, 120.5939954);
      expect(model.reportID, 'AIvazNAkceYt2kIXBnRu');
      expect(model.responderID, 'cvfDGvUSPOP1PH1GtohGXtx94LA2');
      expect(model.userID, '5RfauaLTbthwdppoW2oe3160tEH3');
      expect(model.updatedAt, DateTime(2026, 10, 10, 14, 38, 47, 237, 622));
    });

    test('accepts integer coordinates and falls back to the node key', () {
      final model = ResponderLocationModel.tryFromValue(
        {'latitude': 15, 'longitude': 120},
        fallbackReportID: 'abc',
      );

      expect(model!.latitude, 15.0);
      expect(model.longitude, 120.0);
      expect(model.reportID, 'abc');
      expect(model.responderID, '');
      expect(model.updatedAt, isNull);
    });

    test('returns null when the node is missing or has no coordinates', () {
      expect(
        ResponderLocationModel.tryFromValue(null, fallbackReportID: 'abc'),
        isNull,
      );
      expect(
        ResponderLocationModel.tryFromValue(
          {'latitude': 15.1},
          fallbackReportID: 'abc',
        ),
        isNull,
      );
      expect(
        ResponderLocationModel.tryFromValue(
          {'latitude': 'x', 'longitude': 'y'},
          fallbackReportID: 'abc',
        ),
        isNull,
      );
    });

    test('rejects out-of-range coordinates', () {
      expect(
        ResponderLocationModel.tryFromValue(
          {'latitude': 95, 'longitude': 120},
          fallbackReportID: 'abc',
        ),
        isNull,
      );
    });

    test('age is measured from updatedAt', () {
      final model = ResponderLocationModel.tryFromValue(
        {
          'latitude': 15.1,
          'longitude': 120.5,
          'updatedAt': '2026-10-10T14:38:47',
        },
        fallbackReportID: 'abc',
      )!;

      expect(
        model.age(DateTime(2026, 10, 10, 14, 39, 17)),
        const Duration(seconds: 30),
      );
    });
  });
}
