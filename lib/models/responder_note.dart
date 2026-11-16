import '/utils/epoch_millis.dart';

/// One entry of `responses/{id}.responderNotes`, written by the assigned
/// responder from the mobile app:
///
/// ```
/// { authorID, authorName, createdAt, editedAt, text }
/// ```
///
/// Parsing is forgiving: timestamps may be Firestore [Timestamp]s or epoch
/// milliseconds ([parseEpochMillis] reads both), and a note with no text is
/// skipped rather than shown as an empty bubble.
class ResponderNote {
  final String authorID;
  final String authorName;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final String text;

  const ResponderNote({
    required this.authorID,
    required this.authorName,
    required this.text,
    this.createdAt,
    this.editedAt,
  });

  /// True once the author changed the note after posting it. A note written
  /// with `editedAt` equal to `createdAt` counts as never edited.
  bool get isEdited {
    final edited = editedAt;
    final created = createdAt;

    if (edited == null) return false;
    if (created == null) return true;

    return edited.isAfter(created.add(const Duration(seconds: 1)));
  }

  static DateTime? _date(Object? raw) {
    final ms = parseEpochMillis(raw);

    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static String _string(Object? raw) => raw is String ? raw.trim() : '';

  static ResponderNote? tryParse(Object? raw) {
    if (raw is! Map) return null;

    final text = _string(raw['text']);

    if (text.isEmpty) return null;

    return ResponderNote(
      authorID: _string(raw['authorID']),
      authorName: _string(raw['authorName']),
      text: text,
      createdAt: _date(raw['createdAt']),
      editedAt: _date(raw['editedAt']),
    );
  }

  /// Every readable note, oldest first (a timeline). Notes with no date keep
  /// their stored position at the end; equal dates keep their stored order.
  static List<ResponderNote> parseAll(List<dynamic> raw) {
    final indexed = <({int index, ResponderNote note})>[];

    for (var i = 0; i < raw.length; i++) {
      final note = tryParse(raw[i]);

      if (note != null) indexed.add((index: i, note: note));
    }

    indexed.sort((a, b) {
      final x = a.note.createdAt;
      final y = b.note.createdAt;

      if (x != null && y != null) {
        final byDate = x.compareTo(y);

        if (byDate != 0) return byDate;
      } else if (x != null) {
        return -1;
      } else if (y != null) {
        return 1;
      }

      return a.index.compareTo(b.index);
    });

    return [for (final item in indexed) item.note];
  }
}
