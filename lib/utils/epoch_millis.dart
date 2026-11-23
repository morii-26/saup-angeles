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

// ---------------------------------------------------------------------------
// DateTime parsing for `users` fields stored as int64 (epoch milliseconds):
// `createdAt`, `birthDate`, ...
// ---------------------------------------------------------------------------

/// Values below this are read as epoch SECONDS instead of milliseconds, but
/// only when the caller opts in (see `secondsBelow`). 1e11 ms is March 1973 and
/// 1e11 s is the year 5138, so no real account-creation time is ambiguous.
const int kEpochSecondsCutoff = 100000000000;

/// Converts whatever a date field holds into a local [DateTime], or null.
/// Never throws, whatever the Firestore document contains:
///
///  * int / whole or fractional double   epoch milliseconds (int64 in Firestore)
///  * [Timestamp] / [DateTime]           legacy documents
///  * numeric String ("1760431200000")   imports
///  * ISO-8601 String ("1999-05-04")     hand-edited documents
///  * Map {seconds|_seconds, nanoseconds|_nanoseconds}
///                                       a Timestamp that went through JSON
///
/// [allowNegative] keeps dates before 1970 (needed for `birthDate`).
/// [secondsBelow]: when set, magnitudes below it are treated as epoch seconds
/// (use [kEpochSecondsCutoff] for `createdAt`; never for `birthDate`, where
/// a 1972 birth in milliseconds is a small number).
DateTime? parseEpochDateTime(
  Object? raw, {
  bool allowNegative = false,
  int? secondsBelow,
}) {
  if (raw == null) return null;

  if (raw is DateTime) return raw.toLocal();
  if (raw is Timestamp) return raw.toDate();

  if (raw is Map) {
    final seconds = raw['seconds'] ?? raw['_seconds'];
    final nanos = raw['nanoseconds'] ?? raw['_nanoseconds'];

    if (seconds is! num || !seconds.isFinite) return null;

    final ms = seconds.toInt() * 1000 +
        (nanos is num && nanos.isFinite ? nanos.toInt() ~/ 1000000 : 0);

    if (ms < 0 && !allowNegative) return null;
    if (ms.abs() > _maxEpochMillis) return null;

    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  int? ms;

  if (raw is int) {
    ms = raw;
  } else if (raw is num) {
    ms = raw.isFinite ? raw.round() : null;
  } else if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    ms = int.tryParse(text) ?? double.tryParse(text)?.round();

    if (ms == null) return DateTime.tryParse(text)?.toLocal();
  }

  if (ms == null) return null;

  if (secondsBelow != null && ms.abs() < secondsBelow) ms = ms * 1000;

  if (ms < 0 && !allowNegative) return null;
  if (ms.abs() > _maxEpochMillis) return null;

  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// `birthDate` as a [DateTime]: keeps pre-1970 births, and rejects values
/// that cannot be a birth (before 1900 or after [now]), which means the field
/// holds something else.
DateTime? parseBirthDate(Object? raw, {DateTime? now}) {
  final date = parseEpochDateTime(raw, allowNegative: true);

  if (date == null) return null;
  if (date.year < 1900) return null;
  if (date.isAfter(now ?? DateTime.now())) return null;

  return date;
}

/// Full years between [birth] and [now].
int ageOn(DateTime birth, DateTime now) {
  var years = now.year - birth.year;

  final birthdayPassed = now.month > birth.month ||
      (now.month == birth.month && now.day >= birth.day);

  if (!birthdayPassed) years--;

  return years < 0 ? 0 : years;
}

final _dateOnlyFormat = DateFormat('MMM d, yyyy', 'en_US');

/// `Oct 12, 2026`, or [fallback] when there is no date.
String formatDateOnly(DateTime? date, {String fallback = '-'}) =>
    date == null ? fallback : _dateOnlyFormat.format(date);
