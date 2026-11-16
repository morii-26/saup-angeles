/// Up to two upper-case letters for an avatar: the first letter of the first
/// word and of the last word ("Mel Adam Ignacio" -> "MI", "Mel" -> "M").
/// Returns '' when [name] has no letters or digits, so the caller can fall
/// back to a person icon.
String initialsOf(String? name) {
  final words = (name ?? '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  if (words.isEmpty) return '';

  String first(String word) {
    final match = RegExp(r'[\p{L}\p{N}]', unicode: true).firstMatch(word);
    return match == null ? '' : match.group(0)!.toUpperCase();
  }

  final head = first(words.first);
  final tail = words.length > 1 ? first(words.last) : '';

  return '$head$tail';
}
