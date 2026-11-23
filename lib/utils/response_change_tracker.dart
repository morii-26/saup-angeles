import '/enum/report_status.dart';
import '/models/responder_attachment.dart';
import '/models/responder_note.dart';
import '/models/response_model.dart';

/// What one snapshot of a response changed, compared with the last one seen.
class ResponseDelta {
  const ResponseDelta({
    this.previousStatus,
    this.status = ReportStatus.pending,
    this.newNotes = const [],
    this.newAttachments = const [],
    this.materialChange = false,
    this.fromLocalWrite = false,
  });

  /// A delta for a response seen for the first time (nothing to compare).
  static const none = ResponseDelta();

  final ReportStatus? previousStatus;
  final ReportStatus status;

  /// Notes / attachments that were not on the response the last time it was
  /// seen. Empty unless the response is still active (see [isActive]).
  final List<ResponderNote> newNotes;
  final List<ResponderAttachment> newAttachments;

  /// Something a dispatcher cares about changed (status, assignment, ETA,
  /// hold, a note, a file, dispatch instructions). Plain re-deliveries of the
  /// same data (server-timestamp confirmation, metadata-only snapshots,
  /// background syncs that rewrite identical values) are NOT material.
  final bool materialChange;

  /// The change came from this browser's own pending write. The dispatcher
  /// caused it, so it never needs a sound.
  final bool fromLocalWrite;

  bool get statusChanged => previousStatus != null && previousStatus != status;

  /// The response is still being worked after this snapshot: neither
  /// resolved nor cancelled (see [ReportStatusX.isClosed]).
  bool get isActive => !status.isClosed;

  bool get hasNewNotes => newNotes.isNotEmpty;
  bool get hasNewAttachments => newAttachments.isNotEmpty;

  /// A genuine change on a response that is not closed, made by somebody
  /// else: the only case where the report-update chime may ring. Moving INTO
  /// `cancelled` is deliberately not one: it is announced by its own
  /// notification (which plays the same chime once), so it must not ring twice.
  bool get shouldChime => materialChange && isActive && !fromLocalWrite;
}

class _Known {
  _Known({
    required this.status,
    required this.fingerprint,
    required this.noteKeys,
    required this.attachmentKeys,
  });

  final ReportStatus status;
  final String fingerprint;
  final Set<String> noteKeys;
  final Set<String> attachmentKeys;
}

/// Remembers the last-seen state of each response so a snapshot can be
/// reduced to "what actually changed".
///
/// Pure Dart (no Firestore calls), so the rules are unit-tested.
class ResponseChangeTracker {
  final Map<String, _Known> _known = {};

  /// Records [response] without reporting anything. Used for the first
  /// snapshot of the stream, so existing responses never fire sounds or
  /// notifications when the dashboard opens.
  void seed(ResponseModel response) {
    _known[response.responseID] = _capture(response);
  }

  /// Compares [response] with what was last seen, remembers it, and returns
  /// the difference. An unseen response is seeded and reports no change.
  ///
  /// [fromLocalWrite] is `metadata.hasPendingWrites` of the snapshot. State is
  /// still recorded, so the server-confirmed echo of the same write arrives
  /// with an identical fingerprint and stays silent too.
  ResponseDelta apply(ResponseModel response, {bool fromLocalWrite = false}) {
    final previous = _known[response.responseID];
    final current = _capture(response);

    _known[response.responseID] = current;

    if (previous == null) return ResponseDelta.none;

    final active = !response.status.isClosed;

    return ResponseDelta(
      previousStatus: previous.status,
      status: response.status,
      // Notes and files only count while the incident is active: once it is
      // resolved or cancelled nobody is being alerted about it any more.
      newNotes: !active || fromLocalWrite
          ? const []
          : [
              for (final entry in _notesWithKeys(response))
                if (!previous.noteKeys.contains(entry.key)) entry.note,
            ],
      newAttachments: !active || fromLocalWrite
          ? const []
          : [
              for (final entry in _attachmentsWithKeys(response))
                if (!previous.attachmentKeys.contains(entry.key)) entry.item,
            ],
      materialChange: previous.fingerprint != current.fingerprint,
      fromLocalWrite: fromLocalWrite,
    );
  }

  /// Drops a response that left the query (deleted or no longer routed here).
  void forget(String responseID) => _known.remove(responseID);

  // ---- internals ----------------------------------------------------------

  static _Known _capture(ResponseModel r) {
    return _Known(
      status: r.status,
      fingerprint: _fingerprint(r),
      noteKeys: {for (final e in _notesWithKeys(r)) e.key},
      attachmentKeys: {for (final e in _attachmentsWithKeys(r)) e.key},
    );
  }

  /// Only the fields a dispatcher acts on. An allowlist (not "any field
  /// changed") so server-side bookkeeping can never ring the chime.
  static String _fingerprint(ResponseModel r) {
    final notes = [
      for (final e in _notesWithKeys(r))
        '${e.key}@${e.note.editedAt?.millisecondsSinceEpoch ?? 0}:${fnv1a(e.note.text)}',
    ];
    final files = [for (final e in _attachmentsWithKeys(r)) e.key];

    return [
      r.status.name,
      r.assignedTo,
      r.assignedPartnerID,
      r.teamID,
      r.routingStatus,
      r.heldAt?.millisecondsSinceEpoch ?? 0,
      r.etaSeconds ?? '',
      r.dispatchNotes.length,
      notes.join(','),
      files.join(','),
    ].join('|');
  }

  /// Stable identity of a note that survives edits: its author and creation
  /// time. (A note with no creation time falls back to a hash of its text.)
  static List<({String key, ResponderNote note})> _notesWithKeys(
    ResponseModel r,
  ) {
    return [
      for (final note in r.notes)
        (key: noteKey(note), note: note),
    ];
  }

  static List<({String key, ResponderAttachment item})> _attachmentsWithKeys(
    ResponseModel r,
  ) {
    return [
      for (final item in r.attachments) (key: item.url, item: item),
    ];
  }

  /// See [_notesWithKeys]. Public because notification IDs reuse it.
  static String noteKey(ResponderNote note) {
    final created = note.createdAt?.millisecondsSinceEpoch;

    return '${note.authorID}#${created ?? 't${fnv1a(note.text)}'}';
  }

  /// Fingerprint of the parts of a `reports/{id}` document that change what
  /// the dispatcher is looking at. Per-service state lives on `responses`, so
  /// this only has to cover the shared incident.
  static String reportFingerprint(Map<String, dynamic> data) {
    const keys = [
      'description',
      'additionalInformation',
      'priority',
      'attachments',
      'victims',
      'followUps',
      'secondaryServices',
      'landmark',
      'contactNumber',
    ];

    return [for (final key in keys) '${data[key]}'].join('|');
  }
}

/// 32-bit FNV-1a. Stable across runs and platforms (unlike `hashCode`), so
/// IDs built from it stay the same when the same event is replayed.
String fnv1a(String input) {
  var hash = 0x811c9dc5;

  for (final unit in input.codeUnits) {
    hash ^= unit;
    // hash * 0x01000193 written as shifts and adds: the plain product can
    // pass 2^53, which a browser (where Dart ints are doubles) would round.
    hash = (hash +
            (hash << 1) +
            (hash << 4) +
            (hash << 7) +
            (hash << 8) +
            (hash << 24)) &
        0xffffffff;
  }

  return hash.toRadixString(16);
}
