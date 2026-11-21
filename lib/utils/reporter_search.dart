/// Pure helpers for the reporter autocomplete (Log SMS Report). The search
/// is by reporter name only; user IDs are never matched or shown.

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
/// 0 = the name starts with what was typed,
/// 1 = every typed word starts a word of the name.
/// Ties are broken alphabetically by the caller. Only the name is ranked: the
/// search never looks at the user ID.
int reporterMatchRank({required String fullName, required String query}) {
  final q = query.trim().toLowerCase();

  return fullName.toLowerCase().startsWith(q) ? 0 : 1;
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

/// Local, case-insensitive search of an already-loaded reporter directory,
/// by NAME ONLY. User IDs and contact numbers are never matched (the contact
/// number has its own field in the form), so typing an ID or a number finds
/// nothing here.
///
/// A name matches when every typed word starts a word of it
/// ([reporterNameMatches]), in any order, so "Mel Ignacio", "Ignacio Mel" and
/// "Ignacio, Mel" all find the same account. Best matches come first:
///
///  0 the full name starts with the text
///  1 every typed word starts a name word
///
/// Ties are alphabetical. Returns at most [limit]; [] for under 2 characters.
List<M> searchReporterDirectory<M>(
  Iterable<M> directory,
  String query, {
  required String Function(M) nameOf,
  int limit = 8,
}) {
  final q = query.trim();

  if (q.length < 2) return const [];

  final nameQuery = reporterQueryTokens(q).join(' ');

  if (nameQuery.isEmpty) return const [];

  final ranked = <({int tier, M item})>[];

  for (final item in directory) {
    final name = nameOf(item);

    if (!reporterNameMatches(name, nameQuery)) continue;

    ranked.add((
      tier: reporterMatchRank(fullName: name, query: q),
      item: item,
    ));
  }

  ranked.sort((a, b) {
    if (a.tier != b.tier) return a.tier.compareTo(b.tier);

    return nameOf(a.item).toLowerCase().compareTo(nameOf(b.item).toLowerCase());
  });

  return [for (final r in ranked.take(limit)) r.item];
}
