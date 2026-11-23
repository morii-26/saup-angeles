import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import '/enum/consent_status.dart';
import '/enum/guardian_relationship.dart';
import '/enum/rejection_code.dart';
import '/enum/verification_status.dart';
import '/utils/epoch_millis.dart';
import '/utils/title_case.dart';

/// Field names on a `users` document that the verification review reads and
/// writes — the single place the repository and the model share them.
abstract final class UserVerificationFields {
  /// VerificationStatusEnum `.name`: pending / approved / rejected.
  static const status = 'verificationStatus';

  /// RejectionCodeEnum `.name`. Set only while rejected.
  static const rejectionCode = 'rejectionCode';

  /// The admin's free-text note. Set only while rejected.
  static const rejectionReason = 'rejectionReason';

  /// Whether a rejected user may re-upload and be reviewed again.
  static const canResubmit = 'canResubmit';

  /// When the decision was made: milliseconds since the Unix epoch.
  static const reviewedAt = 'reviewedAt';

  /// Uid of the Super Admin who made the decision.
  static const reviewedBy = 'reviewedBy';

  /// When the account started waiting for review: a Timestamp stamped by the
  /// notifyVerificationArrival Cloud Function when setup finished or a
  /// rejected account resubmitted. Clients never write it.
  static const submittedAt = 'verificationSubmittedAt';
}

/// Field names of the minor-guardian consent data on a `users` document.
/// The consent process itself (emails, approval) runs outside the dashboard;
/// the Super Admin only reads these fields, and may reset the send counter.
abstract final class GuardianConsentFields {
  static const guardianName = 'guardianName';

  /// The guardian's email address.
  static const guardianContact = 'guardianContact';

  /// GuardianRelationshipEnum `.name`.
  static const guardianRelationship = 'guardianRelationship';

  /// ConsentStatusEnum `.name`.
  static const status = 'consentStatus';

  /// Emails sent so far (max [maxSends]).
  static const sendCount = 'consentSendCount';

  /// When the last consent email went out. Written only by Cloud Functions.
  /// May be a Timestamp, int64 epoch milliseconds or an ISO-8601 string.
  static const lastSentAt = 'consentLastSentAt';

  /// The send limit. Enforced outside the dashboard; shown here, and it is
  /// what unlocks the "Reset Send Limit" action.
  static const maxSends = 5;
}

/// Field names of the legal-terms acceptance data on a `users` document.
abstract final class UserLegalFields {
  /// When the user accepted the Terms / Privacy Policy. Same tolerated
  /// formats as [GuardianConsentFields.lastSentAt].
  static const acceptedAt = 'legalAcceptedAt';
}

/// One verification document found on a user profile.
class CredentialDoc {
  /// Readable label, e.g. "Id Front".
  final String label;

  /// An https URL, a gs:// URL, or a Storage path. Resolved to a download
  /// URL on demand (see credentialUrlProvider).
  final String source;

  const CredentialDoc({required this.label, required this.source});

  /// Firebase download URLs carry the object path URL-encoded, so decode
  /// before looking at the extension.
  String get _plain =>
      Uri.decodeFull(source.split('?').first).toLowerCase();

  bool get isPdf => _plain.endsWith('.pdf');

  /// Anything that is not a PDF is tried as an image first.
  bool get isImage => !isPdf;
}

/// A citizen/reporter profile from the `users` collection, as the Super
/// Admin reviews it.
class CitizenUser {
  final String uid;
  final String fullName;
  final String email;
  final String phone;
  /// Parsed `verificationStatus` (a missing or unknown value is pending).
  final VerificationStatusEnum verificationStatus;

  bool get isVerified => verificationStatus == VerificationStatusEnum.approved;
  bool get isRejected => verificationStatus == VerificationStatusEnum.rejected;

  /// Waiting for a decision (the same test the User Verification counts use).
  bool get isPending => !isVerified && !isRejected;

  /// Why the account was rejected. Null for documents rejected before codes
  /// existed (those only carry [rejectionReason]).
  final RejectionCodeEnum? rejectionCode;

  /// The admin's free-text note (only set when rejected).
  final String? rejectionReason;

  /// Whether the user may re-upload their documents. Only meaningful when
  /// [rejectionCode] is set; older rejections never stored it.
  final bool canResubmit;

  /// When the decision was made, in milliseconds since the Unix epoch
  /// (AppClock.realNow().millisecondsSinceEpoch), or null while there is no
  /// decision (pending). Older documents may hold a Firestore Timestamp
  /// instead; parseEpochMillis reads both. Falls back to the old `rejectedAt`
  /// value for older rejections.
  final int? reviewedAt;

  /// Uid of the Super Admin who made the decision.
  final String? reviewedBy;

  DateTime? get reviewedDate => reviewedAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(reviewedAt!);

  /// `Oct 12, 2026 - 3:45 PM`, or null when there is no decision yet.
  String? get reviewedAtLabel {
    final ms = reviewedAt;

    return ms == null ? null : ms.toReadableDateTime();
  }
  final DateTime? createdAt;

  /// When the reporter last saved changes to their profile (`users.updatedAt`,
  /// falling back to the older `profileUpdatedAt` key when only that exists).
  /// The reporter app may write it as a Firestore Timestamp, int64 epoch
  /// milliseconds, a numeric string or an ISO-8601 string; every one of them
  /// reads here and anything else (or a missing field) is null, never an
  /// exception.
  final DateTime? updatedAt;

  /// `Oct 12, 2026 - 3:45 PM`, or null when the update time is unknown.
  String? get updatedAtLabel {
    final at = updatedAt;
    if (at == null) return null;

    return at.millisecondsSinceEpoch.toReadableDateTime();
  }

  /// Date of birth. Stored as int64 epoch milliseconds in `users`; null when
  /// missing or unreadable.
  final DateTime? birthDate;

  /// `May 4, 1999 (age 27)`, or null when there is no readable birth date.
  String? get birthDateLabel {
    final birth = birthDate;
    if (birth == null) return null;

    return '${formatDateOnly(birth)} (age ${ageOn(birth, AppClock.now())})';
  }

  /// `Oct 12, 2026 - 3:45 PM`, or null when the creation time is unknown.
  String? get createdAtLabel => createdAt?.millisecondsSinceEpoch
      .toReadableDateTime(fallback: '');

  /// When the account started waiting for review. Null for accounts that were
  /// already pending before the stamp existed.
  final DateTime? submittedAt;

  /// When to start counting the wait: the stamped submission time, or for
  /// older accounts the day the account was created (which can overstate it).
  DateTime? get waitingSince => submittedAt ?? createdAt;

  /// True once the user has finished setting up their profile in the
  /// reporter app (`isSetup == true`). Missing, null or false all read as
  /// false. Only set-up accounts are reviewed in the verification queue.
  final bool isSetup;
  final DateTime? verifiedAt;
  final String? photoUrl;

  /// Minor-account guardian data. [consentStatus] is
  /// [ConsentStatusEnum.notRequired] for adults.
  final ConsentStatusEnum consentStatus;
  final String guardianName;
  final String guardianContact;
  final GuardianRelationshipEnum? guardianRelationship;

  /// Consent emails sent so far.
  final int consentSendCount;

  /// When the last guardian-consent email was sent (`consentLastSentAt`).
  /// Reads a Firestore Timestamp, int64 epoch milliseconds (or seconds), a
  /// numeric string or an ISO-8601 string; a missing, null or unreadable
  /// value is null, never an exception.
  final DateTime? consentLastSentAt;

  /// When the user accepted the legal terms (`legalAcceptedAt`). Same
  /// tolerant parsing as [consentLastSentAt]; null when never accepted or
  /// unreadable.
  final DateTime? legalAcceptedAt;

  /// `Oct 12, 2026 - 3:45 PM`, or null when no consent email was sent.
  String? get consentLastSentAtLabel => consentLastSentAt
      ?.millisecondsSinceEpoch
      .toReadableDateTime();

  /// `Oct 12, 2026 - 3:45 PM`, or null when the terms were not accepted.
  String? get legalAcceptedAtLabel => legalAcceptedAt
      ?.millisecondsSinceEpoch
      .toReadableDateTime();

  /// A minor account: anything whose consent status is not "not required".
  bool get isMinorAccount => consentStatus != ConsentStatusEnum.notRequired;

  /// All consent emails used up: the only state where an admin may reset.
  bool get consentLimitReached =>
      consentSendCount >= GuardianConsentFields.maxSends;

  /// Prank reports counted against the account (written only by the
  /// setReportPrankFlag Cloud Function). 0 when absent.
  final int prankStrikes;

  /// When the account was locked for prank reports, if it is.
  final DateTime? deactivatedAt;

  /// Whether the account is active. The reporter app stores the NEGATIVE
  /// (`isDeactivated: true`), which read as a double negative in the review
  /// dialog, so it is flipped once here: an account is active unless
  /// `isDeactivated` is true or an explicit `isActive` is false. A missing
  /// field means active. `true` / `false` saved as text are understood too.
  final bool isActive;

  /// `Oct 12, 2026 - 3:45 PM`, or null when the account is active or the
  /// deactivation time is unknown.
  String? get deactivatedAtLabel => isActive
      ? null
      : deactivatedAt?.millisecondsSinceEpoch.toReadableDateTime();

  /// 4+ pranks: reporting banned until a Super Admin lifts it.
  final bool reportingBanned;

  /// End of a 7 / 30 day reporting suspension (`reportingSuspendedUntil`), or
  /// null. Past, it no longer blocks anything, but nothing is written when it
  /// passes, so it is always read against the clock (see [prankLockedAt]).
  final DateTime? reportingSuspendedUntil;

  /// Locked by the old "deactivate at 2 strikes" rule (`isDeactivated` with
  /// `deactivationReason == 'prank_reports'`).
  final bool legacyPrankLock;

  /// [id check] Set by the mobile app: true when the name / birth date typed at
  /// registration matched the ID's OCR text. null = field absent (older
  /// accounts). false means "not confirmed" (also set when the user edits name
  /// or birth date after scanning), not necessarily a mismatch.
  final bool? idDetailsMatched;

  /// [duplicates] Written by the mobile nameDobCheck function: another account
  /// has the same name + birth date. A hint for the reviewer only; never an
  /// automatic rejection (use RejectionCodeEnum.duplicateAccount if confirmed).
  final bool possibleDuplicate;

  /// Whether the account is locked BY the prank-report feature (not
  /// deactivated for any other reason) at [now]: the accounts the Appeals tab
  /// lists. A suspension drops out of this by itself when it ends.
  bool prankLockedAt(DateTime now) =>
      reportingBanned ||
      legacyPrankLock ||
      (reportingSuspendedUntil?.isAfter(now) ?? false);

  /// [prankLockedAt] for the current time.
  bool get prankLocked => prankLockedAt(AppClock.realNow());

  /// Verification documents discovered on the profile.
  final List<CredentialDoc> credentials;

  /// Remaining plain fields, for context in the review dialog.
  final Map<String, String> details;

  const CitizenUser({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.verificationStatus,
    required this.rejectionCode,
    required this.rejectionReason,
    required this.canResubmit,
    required this.reviewedAt,
    required this.reviewedBy,
    required this.createdAt,
    this.updatedAt,
    this.birthDate,
    required this.submittedAt,
    required this.isSetup,
    required this.verifiedAt,
    required this.photoUrl,
    required this.credentials,
    required this.details,
    this.consentStatus = ConsentStatusEnum.notRequired,
    this.guardianName = '',
    this.guardianContact = '',
    this.guardianRelationship,
    this.consentSendCount = 0,
    this.consentLastSentAt,
    this.legalAcceptedAt,
    this.prankStrikes = 0,
    this.deactivatedAt,
    this.isActive = true,
    this.reportingBanned = false,
    this.reportingSuspendedUntil,
    this.legacyPrankLock = false,
    this.idDetailsMatched,
    this.possibleDuplicate = false,
  });

  // Keys already shown in the header/table, never repeated under "details".
  static const _shownKeys = {
    'verificationStatus', 'verifiedAt', 'verifiedBy', 'rejectionReason',
    'rejectionCode', 'canResubmit', 'reviewedAt', 'reviewedBy',
    'rejectedAt', 'rejectedBy', 'createdAt', 'verificationSubmittedAt',
    // Shown once, as the single "Updated At" field, never in the generic list.
    'updatedAt', 'profileUpdatedAt', 'updated_at', 'profile_updated_at',
    'birthDate',
    // Parsed into consentLastSentAt / legalAcceptedAt and shown as labelled
    // fields, so the generic list never prints them as raw numbers.
    'consentLastSentAt', 'legalAcceptedAt',
    // Shown once, as the positive "Active" field (and "Deactivated On").
    'isDeactivated', 'isActive', 'deactivatedAt',
    'isSetup', 'firstName',
    // [id check] Parsed into idDetailsMatched / possibleDuplicate; the hashes
    // and counters are server-side only and never belong in the review dialog.
    'idDetailsMatched', 'possibleDuplicate', 'nameDobHash', 'idNumberHash',
    'idNumberLast4', 'reportCancelCount', 'medicalUpdatedAt',
    'middleName', 'lastName', 'fullName', 'displayName', 'name', 'email',
    'phone', 'phoneNumber', 'contactNumber', 'photoURL', 'photoUrl',
  };

  // Prank moderation audit fields. They stay in Firestore (written by the
  // setReportPrankFlag Cloud Function and the Prank Appeals lift-lock) but are
  // not shown in the User Review Dialog's generic "Profile Details" list.
  static const _prankAuditKeys = {
    'prankWarningAt',
    'prankWarningMessage',
    'prankStrikeResetAt',
  };

  // Never treated as documents or details.
  static final _skipKey = RegExp(
    r'(avatar|profilepic|profilephoto|fcm|token|password)',
    caseSensitive: false,
  );

  // Privacy guard for the Super Admin verification review. A Super Admin only
  // needs to confirm WHO the person is, so these never reach the dialog.
  //
  //  * Technical fields with no review value.
  //  * medicalSharingConsent: the consent flag belongs to the medical
  //    section, which is not part of verification at all.
  //  * Anything medical. Matched by pattern (not an exact list) so a medical
  //    field the reporter app adds later is hidden by default instead of
  //    leaking into "Profile Details". Covers bloodType, allergies,
  //    medicalConditions, medications, vaccineType, height, weight, etc.
  //
  // Applied to BOTH details and credentials, so a medical document (e.g. a
  // vaccine card URL) can't show up as a verification document either.
  static const _hiddenKeys = {
    'languagecode',
    'idnumberhash',
    'medicalsharingconsent',
    // The user's own ID is internal; the reviewer identifies people by name.
    'uid',
    'userid',
    'user_id',
    'id',
  };

  static final _medicalKey = RegExp(
    r'(medic|blood|allerg|vaccin|height|weight|diagnos|health|condition|disabilit)',
    caseSensitive: false,
  );

  // Any key that is just an ID (id, uid, userID, user_id, reporterId ...).
  static final _idKey = RegExp(
    r'^(user|reporter|citizen|account)?[\s_\-]*(uid|id)$',
    caseSensitive: false,
  );

  static bool _isHiddenKey(String key) =>
      _hiddenKeys.contains(key.toLowerCase()) ||
      _idKey.hasMatch(key.trim()) ||
      _medicalKey.hasMatch(key);

  static final _fileLike = RegExp(
    r'^[\w\-./ %]+\.(png|jpe?g|webp|gif|heic|pdf)$',
    caseSensitive: false,
  );

  static const _urlKeys = ['url', 'downloadURL', 'downloadUrl', 'link'];

  factory CitizenUser.fromMap(Map<String, dynamic> map, String id) {
    String text(List<String> keys) {
      for (final k in keys) {
        final v = map[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return '';
    }

    // int64 epoch milliseconds (current format), or a legacy Timestamp;
    // never throws. `createdAt` also accepts epoch seconds.
    DateTime? time(String key) =>
        parseEpochDateTime(map[key], secondsBelow: kEpochSecondsCutoff);

    // int, legacy Timestamp or numeric string; never throws.
    int? millis(String key) => parseEpochMillis(map[key]);

    // A boolean, or one saved as text; anything else is neither.
    bool isTrue(Object? v) =>
        v == true || (v is String && v.trim().toLowerCase() == 'true');
    bool isFalse(Object? v) =>
        v == false || (v is String && v.trim().toLowerCase() == 'false');

    final composed = [
      text(['firstName']),
      text(['middleName']),
      text(['lastName']),
    ].where((p) => p.isNotEmpty).join(' ');

    final credentials = <CredentialDoc>[];
    final details = <String, String>{};

    for (final entry in map.entries) {
      final key = entry.key;

      if (entry.value is String && (entry.value as String).trim() == id) {
        continue;
      }

      if (_shownKeys.contains(key) ||
          _prankAuditKeys.contains(key) ||
          _skipKey.hasMatch(key) ||
          _isHiddenKey(key)) {
        continue;
      }

      final before = credentials.length;
      _collect(_pretty(key), entry.value, credentials, 0);

      // Not a document: keep simple scalars as context.
      if (credentials.length == before) {
        final v = entry.value;
        if (v is String && v.trim().isNotEmpty) {
          final lower = v.trim().toLowerCase();

          // A boolean saved as text reads better as Yes / No too.
          details[_pretty(key)] = lower == 'true'
              ? 'Yes'
              : lower == 'false'
                  ? 'No'
                  : v.length > 200
                      ? '${v.substring(0, 200)}...'
                      : v;
        } else if (v is bool) {
          details[_pretty(key)] = v ? 'Yes' : 'No';
        } else if (v is num) {
          details[_pretty(key)] = '$v';
        } else if (v is Timestamp) {
          details[_pretty(key)] = v.toDate().toIso8601String();
        } else if (v is GeoPoint) {
          details[_pretty(key)] = '${v.latitude}, ${v.longitude}';
        }
      }
    }

    final photo = text(['photoURL', 'photoUrl']);

    return CitizenUser(
      uid: id,
      fullName: composed.isNotEmpty
          ? composed
          : text(['fullName', 'displayName', 'name']),
      email: text(['email']),
      phone: text(['phoneNumber', 'contactNumber', 'phone']),
      verificationStatus:
          VerificationStatusEnum.parse(map[UserVerificationFields.status]),
      rejectionCode: RejectionCodeEnum.tryParse(
        map[UserVerificationFields.rejectionCode] as String?,
      ),
      rejectionReason: text([UserVerificationFields.rejectionReason]).isEmpty
          ? null
          : text([UserVerificationFields.rejectionReason]),
      canResubmit: map[UserVerificationFields.canResubmit] == true,
      // `rejectedAt` is what rejections wrote before reviewedAt existed.
      reviewedAt: millis(UserVerificationFields.reviewedAt) ??
          millis('rejectedAt'),
      reviewedBy: text([UserVerificationFields.reviewedBy]).isEmpty
          ? null
          : text([UserVerificationFields.reviewedBy]),
      createdAt: time('createdAt'),
      updatedAt: time('updatedAt') ?? time('profileUpdatedAt'),
      birthDate: parseBirthDate(map['birthDate'], now: AppClock.now()),
      submittedAt: time(UserVerificationFields.submittedAt),
      isSetup: map['isSetup'] == true,
      verifiedAt: time('verifiedAt'),
      photoUrl: photo.isEmpty ? null : photo,
      credentials: credentials,
      details: details,
      consentStatus: ConsentStatusEnum.parse(map[GuardianConsentFields.status]),
      guardianName: text([GuardianConsentFields.guardianName]),
      guardianContact: text([GuardianConsentFields.guardianContact]),
      guardianRelationship: GuardianRelationshipEnum.tryParse(
        text([GuardianConsentFields.guardianRelationship]),
      ),
      consentSendCount:
          (map[GuardianConsentFields.sendCount] as num?)?.toInt() ?? 0,
      consentLastSentAt: time(GuardianConsentFields.lastSentAt),
      legalAcceptedAt: time(UserLegalFields.acceptedAt),
      prankStrikes: (map['prankStrikes'] as num?)?.toInt() ?? 0,
      deactivatedAt: time('deactivatedAt'),
      isActive: !isTrue(map['isDeactivated']) && !isFalse(map['isActive']),
      reportingBanned: map['reportingBanned'] == true,
      reportingSuspendedUntil: switch (map['reportingSuspendedUntil']) {
        final num ms when ms > 0 =>
          DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
        _ => null,
      },
      idDetailsMatched: map['idDetailsMatched'] is bool
          ? map['idDetailsMatched'] as bool
          : null,
      possibleDuplicate: map['possibleDuplicate'] == true,
      legacyPrankLock: map['isDeactivated'] == true &&
          map['deactivationReason'] == 'prank_reports',
    );
  }

  /// Walks a field value looking for URLs / Storage paths, including lists
  /// and shallow nested maps ({idFront: url, ...} or [{url: ...}, ...]).
  static void _collect(
    String label,
    dynamic value,
    List<CredentialDoc> out,
    int depth,
  ) {
    if (value is String) {
      final s = value.trim();
      final isRemote = s.startsWith('http://') ||
          s.startsWith('https://') ||
          s.startsWith('gs://');

      if (isRemote || _fileLike.hasMatch(s)) {
        out.add(CredentialDoc(label: label, source: s));
      }
    } else if (value is List) {
      for (var i = 0; i < value.length; i++) {
        _collect('$label ${i + 1}', value[i], out, depth + 1);
      }
    } else if (value is Map && depth < 2) {
      for (final k in _urlKeys) {
        final u = value[k];
        if (u is String && u.trim().isNotEmpty) {
          out.add(CredentialDoc(label: label, source: u.trim()));
          return;
        }
      }

      for (final e in value.entries) {
        _collect('$label - ${_pretty('${e.key}')}', e.value, out, depth + 1);
      }
    }
  }

  /// "idFrontImage" / "id_front_image" -> "Id front image".
  static String _pretty(String key) {
    final spaced = key
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (m) => '${m[1]} ${m[2]}',
        )
        .replaceAll('_', ' ')
        .trim()
        .toLowerCase();

    return spaced.isEmpty ? key : toTitleCase(spaced);
  }
}