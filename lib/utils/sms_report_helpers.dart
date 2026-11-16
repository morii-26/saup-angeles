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
///    life-threatening injuries (Yes to Q2);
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
      critical = no(0) || yes(1);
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
