import '/enum/verification_status.dart';
import '/services/clock/app_clock.dart';

/// The parts of a reporter's `users/{uid}` account the Report Details dialog
/// shows: whether it is verified, and the profile picture.
class ReporterAccount {
  final VerificationStatusEnum verificationStatus;

  /// What the account document holds for the picture: normally the Firebase
  /// Storage download URL (https), but a `gs://` link or a Storage path is
  /// understood too. Empty when the reporter never set one.
  final String photo;

  /// Prank reports counted against the account (written by the
  /// setReportPrankFlag Cloud Function). 0 when absent.
  final int prankStrikes;

  /// True while online reporting is suspended or banned for prank reports.
  final bool lockedForPranks;

  /// The address on the reporter's profile (where they are registered), as a
  /// single readable line. Empty when the profile has none. This is NOT where
  /// the emergency is: that is the report's own location.
  final String address;

  const ReporterAccount({
    required this.verificationStatus,
    this.photo = '',
    this.prankStrikes = 0,
    this.lockedForPranks = false,
    this.address = '',
  });

  bool get hasPhoto => photo.isNotEmpty;

  bool get hasAddress => address.isNotEmpty;

  /// Field names a profile picture may be saved under. The first one found
  /// with text wins.
  static const photoFields = [
    // The reporter app saves the picture under `profileURL`; the rest are
    // legacy / alternate spellings kept as fallbacks.
    'profileURL',
    'profileUrl',
    'photoURL',
    'photoUrl',
    'profilePictureURL',
    'profilePictureUrl',
    'profilePicture',
    'profileImageUrl',
    'avatarUrl',
  ];

  /// Field the profile address is saved under in `users/{uid}`. Normally a
  /// string; a map of parts is understood too.
  static const addressFields = ['address'];

  /// When no whole address is stored, the line is assembled from these parts,
  /// most specific first. Within a group the first field found wins.
  static const _addressPartGroups = [
    ['houseNumber', 'unit'],
    ['street', 'streetAddress', 'addressLine1'],
    ['barangay'],
    ['city', 'municipality'],
    ['province'],
  ];

  /// The profile address in [data] as one line, or '' when there is none.
  static String readAddress(Map<String, dynamic> data) {
    for (final field in addressFields) {
      final text = _addressText(data[field]);

      if (text.isNotEmpty) return text;
    }

    return _joinAddressParts(data);
  }

  static String _addressText(Object? value) {
    if (value is String) return value.trim();

    if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      final parts = _joinAddressParts(map);

      if (parts.isNotEmpty) return parts;

      // An unknown shape: keep whatever text it holds rather than lose it.
      return [
        for (final v in map.values)
          if (v is String && v.trim().isNotEmpty) v.trim(),
      ].join(', ');
    }

    return '';
  }

  static String _joinAddressParts(Map<String, dynamic> data) {
    final parts = <String>[];

    for (final group in _addressPartGroups) {
      for (final field in group) {
        final value = data[field];

        if (value is String && value.trim().isNotEmpty) {
          parts.add(value.trim());
          break;
        }
      }
    }

    return parts.join(', ');
  }

  factory ReporterAccount.fromMap(Map<String, dynamic> data) {
    var photo = '';

    for (final field in photoFields) {
      final value = data[field];

      if (value is String && value.trim().isNotEmpty) {
        photo = value.trim();
        break;
      }
    }

    return ReporterAccount(
      verificationStatus: VerificationStatusEnum.parse(
        data['verificationStatus'],
      ),
      photo: photo,
      prankStrikes: (data['prankStrikes'] as num?)?.toInt() ?? 0,
      lockedForPranks: data['reportingBanned'] == true ||
          ((data['reportingSuspendedUntil'] as num?)?.toInt() ?? 0) >
              AppClock.realNow().millisecondsSinceEpoch ||
          (data['isDeactivated'] == true &&
              data['deactivationReason'] == 'prank_reports'),
      address: readAddress(data),
    );
  }
}
