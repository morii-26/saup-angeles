/// The guardian's relationship to the minor, stored as the enum `.name` in
/// `users/{uid}.guardianRelationship` (and `consentRequests.relationship`).
enum GuardianRelationshipEnum {
  mother,
  father,
  grandparent,
  legalGuardian,
  otherRelative;

  static GuardianRelationshipEnum? tryParse(String? value) =>
      value == null ? null : GuardianRelationshipEnum.values.asNameMap()[value];

  String get label => switch (this) {
        mother => 'Mother',
        father => 'Father',
        grandparent => 'Grandparent',
        legalGuardian => 'Legal guardian',
        otherRelative => 'Other relative',
      };
}
