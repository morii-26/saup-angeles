import 'dart:math';
import '/services/clock/app_clock.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';

/// `RPT-YYYYMMDD-XXXXXX`, e.g. `RPT-20261004-960266`.
String generateReferenceNumber({DateTime? now, Random? random}) {
  final date = now ?? AppClock.now();

  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');

  final suffix =
      (random ?? Random.secure()).nextInt(1000000).toString().padLeft(6, '0');

  return 'RPT-$y$m$d-$suffix';
}

/// Fixed pre-call guidance questions per emergency type. Not editable by the
/// dispatcher; keep the wording in sync with the mobile reporting app.
const preCallGuidanceQuestions = <EmergencyType, List<String>>{
  EmergencyType.medical: [
    'Is the person conscious?',
    'Is there life threatening injuries?',
    'Is their current condition intentional?',
    // [rescue] Mobile medical_trapped: a Yes makes the report critical.
    'Is anyone trapped or unable to get out on their own?',
  ],
  EmergencyType.police: [
    'Is the suspect present?',
    'Are there weapons involved?',
    'Is someone injured?',
  ],
  EmergencyType.fire: [
    'Are there people trapped inside?',
    'Is the fire spreading?',
  ],
};

/// Starting priority for an ingested report. The dispatcher can still change
/// it afterwards from Live Incidents.
ReportPriorityEnum defaultPriorityFor(EmergencyType type) {
  switch (type) {
    case EmergencyType.fire:
    case EmergencyType.medical:
      return ReportPriorityEnum.high;
    case EmergencyType.police:
      return ReportPriorityEnum.medium;
  }
}

/// What the guidance answers decide for a new SMS report: the priority and
/// which extra services must be alerted besides the dispatcher's own.
class SmsRouting {
  final ReportPriorityEnum priority;

  /// Services besides the primary one, in a stable order, never containing
  /// the primary and never repeated. Written to `reports.secondaryServices`;
  /// the onReportCreated Cloud Function then creates one
  /// `responses/{reportID}_{service}` per entry and routes it to that
  /// service's nearest active station ("unrouted" when it has none).
  final List<EmergencyType> secondaryServices;

  const SmsRouting({required this.priority, required this.secondaryServices});
}

/// Evaluates the guidance [answers] (in question order, see
/// [preCallGuidanceQuestions]; null = not answered yet) for a report whose
/// primary service is [primary].
///
/// Priority is CRITICAL when:
///  * medical: the person is not conscious (answer No to Q1), or there are
///    life-threatening injuries (Yes to Q2), or someone is trapped / unable to
///    get out on their own (Yes to Q4, the "rescue" question);
///  * fire:    people are trapped (Yes to Q1);
///  * police:  weapons are involved (Yes to Q2) AND either the suspect is
///             present (Yes to Q1) or someone is injured (Yes to Q3).
/// Otherwise HIGH. An unanswered question never raises the priority.
///
/// A secondary service is added on a Yes to:
///  * police  "Is someone injured?"              -> medical
///  * fire    "Are there people trapped inside?" -> medical
///  * fire    "Is the fire spreading?"           -> police
///  * medical "Is their current condition intentional?" -> police
SmsRouting deriveSmsRouting(EmergencyType primary, List<bool?> answers) {
  bool yes(int index) => index < answers.length && answers[index] == true;
  bool no(int index) => index < answers.length && answers[index] == false;

  final secondary = <EmergencyType>[];

  void add(EmergencyType service) {
    if (service != primary && !secondary.contains(service)) {
      secondary.add(service);
    }
  }

  late final bool critical;

  switch (primary) {
    case EmergencyType.medical:
      critical = no(0) || yes(1) || yes(3);
      if (yes(2)) add(EmergencyType.police);
    case EmergencyType.police:
      critical = yes(1) && (yes(0) || yes(2));
      if (yes(2)) add(EmergencyType.medical);
    case EmergencyType.fire:
      critical = yes(0);
      if (yes(0)) add(EmergencyType.medical);
      if (yes(1)) add(EmergencyType.police);
  }

  return SmsRouting(
    priority: critical ? ReportPriorityEnum.critical : ReportPriorityEnum.high,
    secondaryServices: secondary,
  );
}

/// Just the priority of [deriveSmsRouting]. The dispatcher can still change
/// it afterwards from Live Incidents.
ReportPriorityEnum calculateSmsPriority(
  EmergencyType type,
  List<bool?> answers,
) =>
    deriveSmsRouting(type, answers).priority;

/// The `yyyy-MM-dd HH:mm` format the mobile app writes on the SMS "Date:"
/// line (local time of the reporter's phone).
String formatSmsDateTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');

  return '${value.year.toString().padLeft(4, '0')}-${two(value.month)}-'
      '${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
}

/// Reads the date and time a dispatcher copied from the SMS "Date:" line
/// (`2026-11-19 14:05`). Also accepts a `T` between date and time and an
/// optional `:ss`. Null for blank text or anything that is not a real date
/// (so `2026-02-31 10:00` is rejected rather than rolled into March).
DateTime? parseSmsDateTime(String text) {
  final match = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?$',
  ).firstMatch(text.trim());

  if (match == null) return null;

  final parts = [for (var i = 1; i <= 6; i++) int.tryParse(match.group(i) ?? '0') ?? 0];
  final value = DateTime(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);

  final roundTrips = value.year == parts[0] &&
      value.month == parts[1] &&
      value.day == parts[2] &&
      value.hour == parts[3] &&
      value.minute == parts[4];

  return roundTrips ? value : null;
}

/// Validator text for the "Date and Time" box. Blank is fine (optional).
/// [now] is injectable for tests.
String? smsDateTimeError(String text, {DateTime? now}) {
  if (text.trim().isEmpty) return null;

  final value = parseSmsDateTime(text);

  if (value == null) return 'Use the format 2026-11-19 14:05';

  // A phone clock a few minutes ahead is normal; a future day is a typo.
  final limit = (now ?? AppClock.now()).add(const Duration(minutes: 5));

  if (value.isAfter(limit)) return 'That time has not happened yet.';

  return null;
}

/// Reads the accuracy off the SMS "Accuracy:" line: `±12 m`, `12m`, `12.5`.
/// Null for blank text or anything that is not a number above zero.
double? parseAccuracyMeters(String text) {
  final cleaned = text
      .toLowerCase()
      .replaceAll('±', '')
      .replaceAll('+-', '')
      .replaceAll(RegExp(r'meters?|metres?|m\b'), '')
      .replaceAll(',', '.')
      .trim();

  final value = double.tryParse(cleaned);

  if (value == null || !value.isFinite || value <= 0) return null;

  return value;
}

/// Validator text for the "Location Accuracy" box. Blank is fine (optional).
String? accuracyError(String text) {
  if (text.trim().isEmpty) return null;

  final value = parseAccuracyMeters(text);

  if (value == null) return 'Enter the accuracy in metres, like 12';

  if (value > 100000) return 'That accuracy looks too large.';

  return null;
}
