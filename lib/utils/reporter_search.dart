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
/// letters, digits, '_' or '-', at least 6 characters. (Firebase UIDs are
/// letters and digits; '_' and '-' cover custom or imported IDs.)
bool looksLikeUserIdQuery(String query) =>
    RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(query.trim());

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
