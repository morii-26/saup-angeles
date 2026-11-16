import 'package:flutter/material.dart' show DateTimeRange;

import '/models/dispatched_report_entry.dart';

/// Keeps the entries whose [DispatchedReportEntry.occurredAt] falls inside
/// [range], INCLUDING the whole last day (the picker returns midnight of the
/// end date, which would otherwise drop everything that happened that day).
///
/// A null [range] returns [entries] unchanged. An entry with no date can't be
/// placed on a calendar, so it is left out while a range is active.
List<DispatchedReportEntry> filterDispatchedByDateRange(
  List<DispatchedReportEntry> entries,
  DateTimeRange? range,
) {
  if (range == null) return entries;

  final start = DateTime(range.start.year, range.start.month, range.start.day);
  final endExclusive =
      DateTime(range.end.year, range.end.month, range.end.day + 1);

  return entries.where((entry) {
    final at = entry.occurredAt?.toLocal();
    if (at == null) return false;

    return !at.isBefore(start) && at.isBefore(endExclusive);
  }).toList();
}

/// Newest first. Entries without a date go last.
List<DispatchedReportEntry> sortDispatchedNewestFirst(
  Iterable<DispatchedReportEntry> entries,
) {
  final sorted = entries.toList();

  sorted.sort((a, b) {
    final x = a.occurredAt;
    final y = b.occurredAt;

    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;

    return y.compareTo(x);
  });

  return sorted;
}
