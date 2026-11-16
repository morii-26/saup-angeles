enum EmergencyType {
  medical,
  police,
  fire,
}

/// Reads a stored service/incident type, or null when it is missing or
/// unknown (so callers can skip the record instead of misfiling it).
EmergencyType? tryParseEmergencyType(String? value) {
  for (final type in EmergencyType.values) {
    if (type.name == value) return type;
  }
  return null;
}
