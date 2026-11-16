enum RejectionCodeEnum {
  idUnreadable,
  selfieMismatch,
  incompleteInfo,
  duplicateAccount,
  other
  ;

  /// Safe parse: unknown or missing codes become null, never a crash.
  static RejectionCodeEnum? tryParse(String? value) => RejectionCodeEnum.values.asNameMap()[value];
}

extension RejectionCodeMessage on RejectionCodeEnum {
  /// Null means "show only the admin's note, no headline".
  String? get message {
    switch (this) {
      case RejectionCodeEnum.idUnreadable:
        return "Your ID photo could not be read clearly.";
      case RejectionCodeEnum.selfieMismatch:
        return "Your selfie did not match your ID.";
      case RejectionCodeEnum.incompleteInfo:
        return "Some of your information is missing or incorrect.";
      case RejectionCodeEnum.duplicateAccount:
      case RejectionCodeEnum.other:
        return null; // intentionally generic
    }
  }
}

/// Dashboard-side helpers (not part of the shared message contract above).
extension RejectionCodeDashboard on RejectionCodeEnum {
  /// Label for the Super Admin's dropdown and rejection banner.
  String get label {
    switch (this) {
      case RejectionCodeEnum.idUnreadable:
        return 'ID Unreadable';
      case RejectionCodeEnum.selfieMismatch:
        return 'Selfie Mismatch';
      case RejectionCodeEnum.incompleteInfo:
        return 'Incomplete Info';
      case RejectionCodeEnum.duplicateAccount:
        return 'Duplicate Account';
      case RejectionCodeEnum.other:
        return 'Other';
    }
  }

  /// Codes with no standard [message] would leave the user with no
  /// explanation at all, so the admin's note is mandatory for them.
  bool get requiresNotes => message == null;
}