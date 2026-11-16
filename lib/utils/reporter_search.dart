/// Pure helpers for the reporter autocomplete (Log SMS Report).

/// The words of [query], split on whitespace.
List<String> searchTokens(String query) => query
    .trim()
    .split(RegExp(r'\s+'))
    .where((t) => t.isNotEmpty)
    .toList();

/// A word as it might be stored: as typed, Capitalized and UPPERCASE.
/// Firestore prefix queries are case-sensitive, so each is tried.
Set<String> prefixVariants(String token) {
  if (token.isEmpty) return const {};

  final lower = token.toLowerCase();
  final capitalized = lower[0].toUpperCase() + lower.substring(1);

  return {token, capitalized, token.toUpperCase()};
}

/// True for something that could be (the start of) a user ID: one word of
/// letters, digits, '_' or '-', at least 2 characters, so a half-typed ID
/// already finds accounts. (Firebase UIDs are letters and digits; '_' and '-'
/// cover custom or imported IDs.)
bool looksLikeUserIdQuery(String query) =>
    RegExp(r'^[A-Za-z0-9_-]{2,}$').hasMatch(query.trim());

/// Shortest fragment matched ANYWHERE inside a user ID. Shorter fragments
/// only match the start of an ID, otherwise two letters match half the users.
const int kMinIdSubstringLength = 3;

/// The typed query as words: "Ignacio, Mel" and "Ignacio  Mel" both become
/// [Ignacio, Mel]. Commas and semicolons are separators, not part of a name.
List<String> reporterQueryTokens(String query) =>
    searchTokens(query.replaceAll(RegExp(r'[,;]'), ' '));

/// One Firestore prefix query on a name field.
typedef NamePrefixLookup = ({String field, String prefix});

/// The name prefix queries for [query].
///
/// Names are stored as firstName / middleName / lastName, and a dispatcher
/// may type them in any order ("Mel Ignacio", "Ignacio Mel", "Ignacio, Mel").
/// So the FIRST and the LAST typed word are each tried against BOTH the
/// first-name and the last-name field, in the spellings people type
/// ([prefixVariants]). The caller then keeps only accounts whose full name
/// matches every typed word ([reporterNameMatches]), which is what brings in
/// middle names and rejects the loose hits.
///
/// At most 2 words x 2 fields x 3 spellings = 12 queries.
List<NamePrefixLookup> namePrefixLookups(String query) {
  final tokens = reporterQueryTokens(query);

  if (tokens.isEmpty) return const [];

  final words = {tokens.first, tokens.last};
  final seen = <NamePrefixLookup>{};

  for (final word in words) {
    for (final field in const ['firstName', 'lastName']) {
      for (final prefix in prefixVariants(word)) {
        seen.add((field: field, prefix: prefix));
      }
    }
  }

  return seen.toList();
}

/// Sort rank of one suggestion (lower comes first):
/// 0 = the typed text IS this account's user ID,
/// 1 = the name starts with what was typed,
/// 2 = everything else. Ties are broken alphabetically by the caller.
int reporterMatchRank({
  required String uid,
  required String fullName,
  required String query,
}) {
  final q = query.trim();

  if (q.isNotEmpty && uid == q) return 0;
  if (fullName.toLowerCase().startsWith(q.toLowerCase())) return 1;

  return 2;
}

/// Every word typed must start a word of [fullName], ignoring case, so
/// "mel igna" matches "Mel Adam Ignacio" but "adam mel" order is irrelevant.
bool reporterNameMatches(String fullName, String query) {
  final words = searchTokens(fullName.toLowerCase());
  final tokens = searchTokens(query.toLowerCase());

  if (tokens.isEmpty) return false;

  return tokens.every((t) => words.any((w) => w.startsWith(t)));
}

/// Sort order for suggestions: names starting with the query first, then
/// alphabetical.
int compareReporterRank(String a, String b, String query) {
  final q = query.trim().toLowerCase();
  final aStarts = a.toLowerCase().startsWith(q);
  final bStarts = b.toLowerCase().startsWith(q);

  if (aStarts != bStarts) return aStarts ? -1 : 1;

  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Local, case-insensitive search of an already-loaded reporter directory.
/// This is what makes the autocomplete work on an INCOMPLETE user ID, which a
/// Firestore query cannot do (it only does case-sensitive prefix matching).
///
/// A user ID matches when it equals, starts with, or (from
/// [kMinIdSubstringLength] characters) contains the typed text. Names match
/// like [reporterNameMatches]; a number-only query of 4+ digits also matches
/// contact numbers. Best matches come first:
///
///  0 exact user ID (as typed)      1 same ID, different case
///  2 ID starts with the text       3 full name starts with the text
///  4 every typed word starts a name word
///  5 ID contains the text          6 contact number contains the digits
///
/// Ties are alphabetical. Returns at most [limit]; [] for under 2 characters.
List<M> searchReporterDirectory<M>(
  Iterable<M> directory,
  String query, {
  required String Function(M) uidOf,
  required String Function(M) nameOf,
  required String Function(M) contactOf,
  int limit = 8,
}) {
  final q = query.trim();

  if (q.length < 2) return const [];

  final qLower = q.toLowerCase();
  final nameQuery = reporterQueryTokens(q).join(' ');
  final idLike = looksLikeUserIdQuery(q);
  final digits = q.replaceAll(RegExp(r'\D'), '');
  final digitsOnly = RegExp(r'^[\d\s+()-]+$').hasMatch(q) && digits.length >= 4;

  final ranked = <({int tier, M item})>[];

  for (final item in directory) {
    final uid = uidOf(item);
    final name = nameOf(item);
    final uidLower = uid.toLowerCase();

    int? tier;

    if (uid == q) {
      tier = 0;
    } else if (idLike && uidLower == qLower) {
      tier = 1;
    } else if (idLike && uidLower.startsWith(qLower)) {
      tier = 2;
    } else if (nameQuery.isNotEmpty && name.toLowerCase().startsWith(qLower)) {
      tier = 3;
    } else if (nameQuery.isNotEmpty && reporterNameMatches(name, nameQuery)) {
      tier = 4;
    } else if (idLike &&
        q.length >= kMinIdSubstringLength &&
        uidLower.contains(qLower)) {
      tier = 5;
    } else if (digitsOnly &&
        contactOf(item).replaceAll(RegExp(r'\D'), '').contains(digits)) {
      tier = 6;
    }

    if (tier != null) ranked.add((tier: tier, item: item));
  }

  ranked.sort((a, b) {
    if (a.tier != b.tier) return a.tier.compareTo(b.tier);

    final byName = nameOf(a.item).toLowerCase().compareTo(
          nameOf(b.item).toLowerCase(),
        );

    return byName != 0 ? byName : uidOf(a.item).compareTo(uidOf(b.item));
  });

  return [for (final r in ranked.take(limit)) r.item];
}
