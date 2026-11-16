import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

// `reviewedAt` (and any other "epoch milliseconds" field) is stored as an int:
// DateTime.now().millisecondsSinceEpoch in Dart, Date.now() in JavaScript.
// Both apps write and read it in that one format.
//
// This file needs only cloud_firestore and intl, so the mobile app can copy it
// as is.

// DateTime can represent +/- 8.64e15 ms around 1970.
const int _maxEpochMillis = 8640000000000000;

/// Reads an epoch-millisecond value written in any format the field has ever
/// held, or null when there is none (missing, null, or unusable):
///
///  * int / whole-number double   the standard format
///  * [Timestamp]                 legacy documents written as Firestore
///                                timestamps
///  * numeric String              what some imports write ("1760431200000")
///
/// Never throws: NaN, infinity, negative and out-of-range values read as null.
int? parseEpochMillis(Object? raw) {
  final int? ms = switch (raw) {
    int v => v,
    double v when v.isFinite => v.toInt(),
    Timestamp v => v.millisecondsSinceEpoch,
    DateTime v => v.millisecondsSinceEpoch,
    String v => int.tryParse(v.trim()),
    _ => null,
  };

  if (ms == null || ms < 0 || ms > _maxEpochMillis) return null;

  return ms;
}

// en_US is built into intl, so no locale data has to be initialised and the
// AM/PM text is the same for every viewer.
final _readableFormat = DateFormat('MMM d, yyyy - h:mm a', 'en_US');

/// Renders epoch milliseconds for people, in the viewer's local time zone:
/// `Oct 12, 2026 - 3:45 PM`.
extension EpochMillisFormatting on int? {
  /// [fallback] is returned for null and for values that are not a valid time,
  /// so a missing or corrupt field never throws inside a build method.
  String toReadableDateTime({String fallback = '-'}) {
    final ms = parseEpochMillis(this);
    if (ms == null) return fallback;

    return _readableFormat.format(DateTime.fromMillisecondsSinceEpoch(ms));
  }
}
