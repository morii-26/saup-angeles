import '/models/responder_model.dart';

/// Lower-cases and collapses whitespace, so " Rescue   1 " finds "Rescue 1".
/// Compare against this, never against the raw text field value.
String normalizeSearchQuery(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Whether [responder] matches the Responder tab's search box.
///
/// [normalizedQuery] must come from [normalizeSearchQuery] and be non-empty.
/// [teamName] is the name of the team the responder is on, already resolved
/// by the caller from `teams/{teamID}` (empty when they have no team or the
/// team no longer exists). Matching it is what lets a dispatcher type a team
/// name and see everyone on that team.
///
/// Plain, case-insensitive "contains" on every field; no Firestore reads.
bool responderMatchesSearch(
  ResponderModel responder,
  String normalizedQuery, {
  String teamName = '',
}) {
  return responder.fullName.toLowerCase().contains(normalizedQuery) ||
      responder.responderCode.toLowerCase().contains(normalizedQuery) ||
      responder.badgeNumber.toLowerCase().contains(normalizedQuery) ||
      responder.rank.toLowerCase().contains(normalizedQuery) ||
      responder.unit.toLowerCase().contains(normalizedQuery) ||
      responder.email.toLowerCase().contains(normalizedQuery) ||
      responder.contactNumber.toLowerCase().contains(normalizedQuery) ||
      teamName.toLowerCase().contains(normalizedQuery);
}
