import 'package:cloud_firestore/cloud_firestore.dart';

/// The reporter's identity as it was when their profile was verified, copied
/// onto the report (`reports/{id}.reporterSnapshot`).
///
/// Written ONLY by the Cloud Functions in functions/verified_snapshot.js and
/// never changed afterwards (firestore.rules treat the field as server-owned),
/// so a reporter who edits their live profile later cannot alter what the
/// Dispatcher and Super Admin dashboards show for an incident that was already
/// filed. Both dashboards read the same shared dialog / table code, so this one
/// model is the single source for both.
///
/// Only what the dashboards display is copied: name, contact number and the
/// profile address. Medical data never enters a snapshot.
class ReporterSnapshot {
  /// Id of the immutable `users/{uid}/verifiedSnapshots/{id}` document this
  /// copy came from (the audit trail behind the report's copy).
  final String snapshotID;
  final String fullName;
  final String contactNumber;

  /// The profile address as one readable line; '' when the profile had none.
  final String address;

  /// When the Super Admin approved the profile (the moment that was locked).
  final DateTime? verifiedAt;

  const ReporterSnapshot({
    required this.snapshotID,
    required this.fullName,
    this.contactNumber = '',
    this.address = '',
    this.verifiedAt,
  });

  bool get hasName => fullName.trim().isNotEmpty;

  /// Null when [raw] is absent or not a map, so a report that predates
  /// snapshots (or whose reporter was never verified) simply has none.
  static ReporterSnapshot? tryParse(Object? raw) {
    if (raw is! Map) return null;

    final map = Map<String, dynamic>.from(raw);

    String text(String key) => (map[key] as String?)?.trim() ?? '';

    final snapshot = ReporterSnapshot(
      snapshotID: text('snapshotID'),
      fullName: text('fullName'),
      contactNumber: text('contactNumber'),
      address: text('address'),
      verifiedAt: (map['verifiedAt'] as Timestamp?)?.toDate(),
    );

    // An empty map is not a snapshot: nothing was locked.
    return snapshot.hasName ||
            snapshot.contactNumber.isNotEmpty ||
            snapshot.address.isNotEmpty
        ? snapshot
        : null;
  }
}
