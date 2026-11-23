import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/enum/prank_dispute_status.dart';
import 'package:capstone_web/models/admin/prank_dispute_model.dart';

void main() {
  group('parsePrankDisputeStatus', () {
    test('reads the three stored values', () {
      expect(parsePrankDisputeStatus('pending'), PrankDisputeStatusEnum.pending);
      expect(parsePrankDisputeStatus('approved'), PrankDisputeStatusEnum.approved);
      expect(parsePrankDisputeStatus('rejected'), PrankDisputeStatusEnum.rejected);
    });

    test('unknown or missing values count as pending', () {
      expect(parsePrankDisputeStatus(null), PrankDisputeStatusEnum.pending);
      expect(parsePrankDisputeStatus('weird'), PrankDisputeStatusEnum.pending);
    });

    test('only approved and rejected are decisions', () {
      expect(PrankDisputeStatusEnum.pending.isDecided, isFalse);
      expect(PrankDisputeStatusEnum.approved.isDecided, isTrue);
      expect(PrankDisputeStatusEnum.rejected.isDecided, isTrue);
    });
  });

  group('PrankDispute.fromMap', () {
    test('maps every field', () {
      final d = PrankDispute.fromMap({
        'reportID': 'r1',
        'userID': 'u1',
        'referenceNumber': 'SA-1',
        'reason': 'It was real',
        'status': 'approved',
        'createdAt': Timestamp.fromDate(DateTime(2026, 11, 20)),
        'reviewedAt': Timestamp.fromDate(DateTime(2026, 11, 21)),
        'reviewedBy': 'Juan Dela Cruz',
        'reviewNote': 'Verified with the caller',
      }, 'r1');

      expect(d.reportID, 'r1');
      expect(d.userID, 'u1');
      expect(d.referenceNumber, 'SA-1');
      expect(d.reason, 'It was real');
      expect(d.status, PrankDisputeStatusEnum.approved);
      expect(d.createdAt, DateTime(2026, 11, 20));
      expect(d.reviewedAt, DateTime(2026, 11, 21));
      expect(d.reviewedBy, 'Juan Dela Cruz');
      expect(d.reviewNote, 'Verified with the caller');
      expect(d.isPending, isFalse);
    });

    test('falls back to the document id and accepts userId / usedID', () {
      expect(PrankDispute.fromMap({'userId': 'u2'}, 'doc').userID, 'u2');
      expect(PrankDispute.fromMap({'usedID': 'u3'}, 'doc').userID, 'u3');

      final d = PrankDispute.fromMap(const {}, 'doc');

      expect(d.reportID, 'doc');
      expect(d.userID, '');
      expect(d.isPending, isTrue);
      expect(d.reviewedBy, isNull);
      expect(d.reviewNote, isNull);
    });
  });
}
