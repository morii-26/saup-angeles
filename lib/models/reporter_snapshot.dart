import '/utils/epoch_millis.dart';

/// The reporter's identity as it was when the report was FILED, copied onto
/// the report (`reports/{id}.reporterSnapshot`).
///
/// Written ONLY by the Cloud Functions in functions/verified_snapshot.js,
/// once, when the report is created, and never changed afterwards
/// (firestore.rules treat the field as server-owned). It therefore stays the
/// same while the report is pending, ongoing and after it is resolved: a
/// reporter who edits their live profile, or gets verified, later cannot
/// alter what the Dispatcher and Super Admin dashboards show for an incident
/// that was already filed. Both dashboards read the same shared dialog / table code, so this one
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

  /// When the reporter last edited the profile this copy was taken from.
  /// Null for a copy taken at verification (no edit was involved) and for
  /// reports that predate it. Read leniently: Timestamp, epoch milliseconds
  /// or an ISO string all work, anything else is null.
  final DateTime? profileUpdatedAt;

  /// Where the copy came from: `creation` (account not verified when the
  /// report was filed, so the profile as it was at filing), `verification`,
  /// `profile_edit` or `legacy`. Empty for reports stamped before this field.
  final String source;

  /// When the copy was written onto the report: moments after it was filed.
  /// Null for reports stamped before this field existed.
  final DateTime? lockedAt;

  /// True when the copy is the profile as it was at filing, not a verified
  /// one.
  bool get isCreationCapture => source == 'creation';

  /// The profile picture as it was when this copy was taken, kept as a Storage
  /// path (`profileSnapshots/{uid}/{id}.jpg`) in a folder only the server
  /// writes, so replacing or deleting the live picture cannot change it.
  /// '' when the reporter had no picture, or it could not be copied.
  final String photoPath;

  /// True when the picture capture ran for this copy (whether or not there was
  /// a picture to keep). False for copies taken before pictures were frozen:
  /// those have no saved picture, and readers may fall back to the live one.
  final bool photoCaptured;

  /// The picture value the copy was taken from (the reporter's stored
  /// `profileURL` at that moment). Only a fallback for display when
  /// [photoPath] is empty because the server could not copy the file.
  final String photoSource;

  /// Why the server could not copy the picture (`path_not_allowed`,
  /// `source_not_allowed`, `copy_failed`, ...). Empty when it worked.
  final String photoCaptureError;

  /// This copy holds its own picture: show [photoPath] and never the live
  /// account's picture.
  bool get hasFrozenPhoto => photoCaptured;

  const ReporterSnapshot({
    required this.snapshotID,
    required this.fullName,
    this.contactNumber = '',
    this.address = '',
    this.verifiedAt,
    this.profileUpdatedAt,
    this.source = '',
    this.lockedAt,
    this.photoPath = '',
    this.photoCaptured = false,
    this.photoSource = '',
    this.photoCaptureError = '',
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
      verifiedAt: parseEpochDateTime(map['verifiedAt']),
      profileUpdatedAt: parseEpochDateTime(map['profileUpdatedAt']),
      source: text('source'),
      lockedAt: parseEpochDateTime(map['lockedAt']),
      photoPath: text('photoPath'),
      photoCaptured: map['photoCaptured'] == true,
      photoSource: text('photoSource'),
      photoCaptureError: text('photoCaptureError'),
    );

    // An empty map is not a snapshot: nothing was locked.
    return snapshot.hasName ||
            snapshot.contactNumber.isNotEmpty ||
            snapshot.address.isNotEmpty
        ? snapshot
        : null;
  }
}
