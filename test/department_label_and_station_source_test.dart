import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/enum/emergency_type.dart';
import 'package:capstone_web/models/audit/audit_action.dart';
import 'package:capstone_web/models/admin/emergency_service_model.dart';
import 'package:capstone_web/utils/admin/department_style.dart';
import 'package:capstone_web/utils/validators.dart';

void main() {
  group('Medical & Rescue is a label only', () {
    test('shows "Medical & Rescue" to the user', () {
      expect(EmergencyType.medical.label, 'Medical & Rescue');
      expect(EmergencyType.police.label, 'Police');
      expect(EmergencyType.fire.label, 'Fire');
    });

    test('the stored key is still "medical"', () {
      // emergencyServices.type and responses/{reportID}_medical depend on it.
      expect(EmergencyType.medical.name, 'medical');
      expect(tryParseEmergencyType('medical'), EmergencyType.medical);
      expect(tryParseEmergencyType('Medical & Rescue'), isNull);
    });
  });

  group('EmergencyServiceModel.isDiscovered', () {
    Map<String, dynamic> doc({Object? source}) => {
          'name': 'Angeles City Fire Station',
          'type': 'fire',
          'address': 'Angeles City, Pampanga',
          'contactNumber': '0453221234',
          'isActive': false,
          'location': const GeoPoint(15.14, 120.58),
          if (source != null) 'source': source,
        };

    test('is true only for stations created by Discover Stations', () {
      final found = EmergencyServiceModel.tryFromMap(
        doc(source: kDiscoveredStationSource),
        'ACFS-01',
      )!;
      final manual = EmergencyServiceModel.tryFromMap(doc(), 'BFP-01')!;
      final other =
          EmergencyServiceModel.tryFromMap(doc(source: 'manual'), 'ACPO-01')!;

      expect(found.isDiscovered, isTrue);
      expect(manual.isDiscovered, isFalse);
      expect(other.isDiscovered, isFalse);
    });

    test('toMap never writes the server-owned source', () {
      final found = EmergencyServiceModel.tryFromMap(
        doc(source: kDiscoveredStationSource),
        'ACFS-01',
      )!;

      expect(found.toMap().containsKey('source'), isFalse);
      expect(found.copyWith(id: 'ACFS-09').isDiscovered, isTrue);
      expect(found.copyWith(id: 'ACFS-09').id, 'ACFS-09');
    });
  });

  group('Station ID change audit action', () {
    test('matches the code the Cloud Function writes', () {
      final action = AuditAction.fromCode('emergency_service.id_changed');

      expect(action, AuditAction.emergencyServiceIdChanged);
      expect(action!.label, 'Station ID changed');
    });
  });

  group('Validators.stationId (used by the Station ID edit)', () {
    test('rejects empty and badly formed IDs', () {
      expect(Validators.stationId(''), isNotNull);
      expect(Validators.stationId('   '), isNotNull);
      expect(Validators.stationId('ACMS'), isNotNull);
      expect(Validators.stationId('ACMS-1'), isNotNull);
      expect(Validators.stationId('acms-12'), isNull);
    });

    test('rejects an ID another station uses, ignoring case', () {
      expect(
        Validators.stationId('acms-02', taken: const ['ACMS-02', 'ACPO-01']),
        isNotNull,
      );
      expect(
        Validators.stationId('ACMS-03', taken: const ['ACMS-02']),
        isNull,
      );
    });
  });
}
