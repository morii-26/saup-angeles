/// What kind of fire an incident is. Only meaningful when the report's
/// emergencyType is fire; null for police/medical reports and for fire
/// reports filed before this field existed.
///
/// Stored in Firestore as the enum's `name` (e.g. "grassOrTrash") in the
/// `fireType` field of the `reports/{reportID}` document, same convention
/// as policeConcernType.
enum FireTypeEnum {
  structure,
  vehicle,
  grassOrTrash,
  electrical,
  gasOrLpg,
  other;

  /// Dispatcher-facing label (table, filter, detail dialog, PDF).
  String get label {
    switch (this) {
      case FireTypeEnum.structure:
        return 'Structure Fire';
      case FireTypeEnum.vehicle:
        return 'Vehicle Fire';
      case FireTypeEnum.grassOrTrash:
        return 'Grass / Trash Fire';
      case FireTypeEnum.electrical:
        return 'Electrical Fire';
      case FireTypeEnum.gasOrLpg:
        return 'Gas / LPG Fire';
      case FireTypeEnum.other:
        return 'Other';
    }
  }

  /// Reads the stored value. null stays null (field absent); an unknown
  /// string falls back to [other] so a newer mobile build can never crash
  /// an older dashboard.
  static FireTypeEnum? tryParse(String? value) {
    if (value == null) return null;
    for (final type in FireTypeEnum.values) {
      if (type.name == value) return type;
    }
    return FireTypeEnum.other;
  }
}
