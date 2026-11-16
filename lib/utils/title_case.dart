/// Short words kept lowercase inside a title ("Arrived on Scene"). The first
/// word is always capitalized. Empty this set to capitalize every word.
const _smallWords = {
  'a',
  'an',
  'and',
  'for',
  'in',
  'of',
  'on',
  'or',
  'the',
  'to',
};

/// Title Case for UI labels: "contact number" -> "Contact Number",
/// "Is verified" -> "Is Verified", "Arrived on scene" -> "Arrived on Scene".
///
/// Words that already carry their own capitals (ID, SMS, PDF, iPhone) are
/// left exactly as written, and each part of a hyphenated word is
/// capitalized ("Pre-call" -> "Pre-Call").
String toTitleCase(String text) {
  final words = text.split(' ');

  for (var i = 0; i < words.length; i++) {
    words[i] = words[i]
        .split('-')
        .map((part) => _titlePart(part, keepSmall: i != 0))
        .join('-');
  }

  return words.join(' ');
}

String _titlePart(String part, {required bool keepSmall}) {
  final firstLetter = part.indexOf(RegExp(r'[A-Za-z]'));

  // "/", "—", "(", numbers: nothing to capitalize.
  if (firstLetter == -1) return part;

  final rest = part.substring(firstLetter + 1);

  // Acronyms and mixed-case words ("ID", "SMS", "iPhone") are intentional.
  if (rest.contains(RegExp(r'[A-Z]'))) return part;

  final core = part.replaceAll(RegExp(r'[^A-Za-z]'), '').toLowerCase();

  if (keepSmall && _smallWords.contains(core)) return part.toLowerCase();

  return part.substring(0, firstLetter) +
      part[firstLetter].toUpperCase() +
      rest;
}