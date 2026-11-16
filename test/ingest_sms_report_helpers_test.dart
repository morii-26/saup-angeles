import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/enum/emergency_type.dart';
import 'package:capstone_web/enum/report_priority.dart';
import 'package:capstone_web/utils/google_maps_url_parser.dart';
import 'package:capstone_web/utils/phone_number.dart';
import 'package:capstone_web/utils/sms_report_helpers.dart';

void main() {
  group('parseGoogleMapsLatLng', () {
    test('q= link', () {
      final r = parseGoogleMapsLatLng(
        'https://maps.google.com/?q=15.1622741,120.5940156',
      );
      expect(r?.latitude, 15.1622741);
      expect(r?.longitude, 120.5940156);
    });

    test('@lat,lng,zoom and !3d!4d pin (pin wins)', () {
      const url =
          'https://www.google.com/maps/place/X/@15.1,120.5,17z/data=!3d15.2!4d120.6';
      final r = parseGoogleMapsLatLng(url);
      expect(r?.latitude, 15.2);
      expect(r?.longitude, 120.6);
    });

    test('bare pair and negative values', () {
      expect(parseGoogleMapsLatLng('15.16, 120.59')?.longitude, 120.59);
      expect(parseGoogleMapsLatLng('-33.86,151.2')?.latitude, -33.86);
    });

    test('addresses, short links and out-of-range return null', () {
      expect(parseGoogleMapsLatLng('Angeles City, Pampanga'), isNull);
      expect(parseGoogleMapsLatLng('https://maps.app.goo.gl/abc123'), isNull);
      expect(parseGoogleMapsLatLng('https://maps.google.com/?q=95,200'), isNull);
    });
  });

  test('contactNumberVariants covers local and international forms', () {
    final v = contactNumberVariants('0917 123 4567');
    expect(v, containsAll(['09171234567', '639171234567', '+639171234567']));
    expect(contactNumberVariants('+63 917 123 4567'), contains('09171234567'));
    expect(contactNumberVariants(''), isEmpty);
  });

  test('generateReferenceNumber format', () {
    final ref = generateReferenceNumber(
      now: DateTime(2026, 10, 4),
      random: Random(1),
    );
    expect(RegExp(r'^RPT-20261004-\d{6}$').hasMatch(ref), isTrue);
  });

  test('default priority and question sets', () {
    expect(defaultPriorityFor(EmergencyType.fire), ReportPriorityEnum.high);
    expect(defaultPriorityFor(EmergencyType.medical), ReportPriorityEnum.high);
    expect(defaultPriorityFor(EmergencyType.police), ReportPriorityEnum.medium);
    expect(preCallGuidanceQuestions[EmergencyType.fire], hasLength(2));
    expect(preCallGuidanceQuestions[EmergencyType.medical], hasLength(3));
    expect(preCallGuidanceQuestions[EmergencyType.police], hasLength(3));
  });
}