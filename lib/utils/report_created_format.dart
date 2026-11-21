import 'package:intl/intl.dart';

// en_US is built into intl, so no locale data has to be initialised and the
// AM/PM text is the same for every viewer.
final _dateFormat = DateFormat('MMM d, yyyy', 'en_US');
final _timeFormat = DateFormat('h:mm a', 'en_US');
final _fullFormat = DateFormat('MMM d, yyyy - h:mm:ss a', 'en_US');

/// "Nov 21, 2026" in the viewer's local time zone, for the Created column's
/// first line.
String reportCreatedDate(DateTime createdAt) =>
    _dateFormat.format(createdAt.toLocal());

/// "3:45 PM", for the Created column's second line.
String reportCreatedTime(DateTime createdAt) =>
    _timeFormat.format(createdAt.toLocal());

/// "Nov 21, 2026 - 3:45:12 PM", the tooltip: the table shows minutes, the
/// tooltip adds seconds so two reports filed in the same minute can be told
/// apart.
String reportCreatedFull(DateTime createdAt) =>
    _fullFormat.format(createdAt.toLocal());
