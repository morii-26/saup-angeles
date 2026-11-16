import '/utils/epoch_millis.dart';

/// One entry of `responses/{id}.dispatchNotes`, written by the dispatcher
/// when they assign (or reassign) a responder:
///
/// ```
/// { authorID, authorName, responderID, responderName, text, createdAt }
/// ```
///
/// It is a separate list from `responderNotes` on purpose: firestore.rules
/// only let the assigned responder write `responderNotes` (and only entries
/// signed with their own uid), while `dispatchNotes` is append-only for the
/// owning station's dispatcher and read-only for everyone else.
///
/// Every dispatch adds one entry, so a reassignment keeps the history.
/// [responderID] says which responder the instruction was written for.
class DispatchNote {
  /// Longest instruction the dialog accepts. Mirrored in firestore.rules.
  static const int maxLength = 500;

  final String authorID;
  final String authorName;
  final String responderID;
  final String responderName;
  final String text;
  final DateTime? createdAt;

  const DispatchNote({
    required this.authorID,
    required this.authorName,
    required this.text,
    this.responderID = '',
    this.responderName = '',
    this.createdAt,
  });

  /// The map appended to `dispatchNotes`. `createdAt` is a client Timestamp,
  /// not FieldValue.serverTimestamp(): Firestore does not allow server
  /// timestamps inside an array.
  Map<String, dynamic> toMap(Object createdAtValue) => {
        'authorID': authorID,
        'authorName': authorName,
        'responderID': responderID,
        'responderName': responderName,
        'text': text,
        'createdAt': createdAtValue,
      };

  static String _string(Object? raw) => raw is String ? raw.trim() : '';

  /// Forgiving parse. An entry with no text is skipped, never shown empty.
  static DispatchNote? tryParse(Object? raw) {
    if (raw is! Map) return null;

    final text = _string(raw['text']);

    if (text.isEmpty) return null;

    final ms = parseEpochMillis(raw['createdAt']);

    return DispatchNote(
      authorID: _string(raw['authorID']),
      authorName: _string(raw['authorName']),
      responderID: _string(raw['responderID']),
      responderName: _string(raw['responderName']),
      text: text,
      createdAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  /// Every readable entry, oldest first (a timeline). Entries without a date
  /// keep their stored order after the dated ones.
  static List<DispatchNote> parseAll(List<dynamic> raw) {
    final indexed = <({int index, DispatchNote note})>[];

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
