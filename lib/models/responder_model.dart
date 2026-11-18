import '/enum/responder_availability.dart';
import '/enum/responder_role.dart';
import '/services/clock/app_clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ResponderModel {
  final String id;
  final String responderCode;
  final String fullName;
  final String email;
  final String contactNumber;
  final ResponderRole role;
  final bool isActive;
  final DateTime createdAt;

  // Dispatch lock — READ-ONLY on the client model.
  //
  // These are written only by the dispatch/release transactions in
  // FirestoreResponderAssignmentRepository. They are intentionally NOT in
  // toMap(): FirestoreDispatchRepository.updateResponder() spreads toMap()
  // into a Firestore update, so including them would let an open Edit dialog
  // with a stale copy silently unlock a responder who was dispatched in the
  // meantime.
  //
  // `isActive`    = the account is enabled (Activate / Deactivate).
  // `isAvailable` = not currently sent to an incident (missing = available).
  final bool isAvailable;
  final String currentReportID;

  // Duty status — whether the responder is on shift. This is separate from the
  // dispatch lock above on purpose:
  //
  //   * `isAvailable` belongs to the dispatch flow: false only while sent to an
  //     incident, and every release path sets it back to true.
  //   * `isOnDuty` belongs to the duty roster: the manual On Duty / Off Duty
  //     switch today, the shift schedule later. Releasing an incident never
  //     touches it, so a responder who went off duty mid-incident is not
  //     put back into rotation when the response ends.
  //
  // Missing = on duty, so existing responders need no backfill. Like the lock,
  // it is READ-ONLY on the client model (not in toMap()): it is written only by
  // FirestoreDispatchRepository.setResponderDuty, so an open Edit dialog with a
  // stale copy can never flip it.
  //
  // Dispatchable = isActive && isOnDuty && isAvailable (see [isDispatchable]).
  final bool isOnDuty;

  // The agency (emergency service) this responder belongs to. Inherited from
  // the creating dispatcher by the `createResponder` Cloud Function and
  // copied onto a report when the responder is dispatched.
  //
  // READ-ONLY on the client, like the dispatch lock above: not in toMap(), so
  // an Edit dialog holding a stale copy can never overwrite it.
  final String assignedAgencyID;
  final String assignedAgencyName;

  // Police buddy system. A partner officer is a NON-LOGIN profile used only
  // to pair with a primary responder when dispatching (see
  // functions/partner_officer.js). It lives in the same `responders`
  // collection, flagged `accountType: 'partner'` / `isDummy: true`, and has
  // no Firebase Auth user behind it. Every list that means "people who can
  // be sent to an incident" must exclude it (see FirestoreResponder
  // AssignmentRepository); only partner pickers include it.
  //
  // [isPartner] is the discriminator, set once by the server and never
  // written from the client (so it is not in toMap()).
  final bool isPartner;
  final String badgeNumber;
  final String rank;
  final String unit;

  // Team Leader designation. A responder is still an EMT / firefighter / etc.
  // by [role]; this flag is an extra designation on top of it, NOT a new role,
  // because `role` is validated against the dispatcher's department on both
  // the client (allowedResponderRolesFor) and the createResponder function.
  //
  // Unlike the dispatch lock it IS editable by a dispatcher, so it is in
  // toMap(). A partner officer is never a team leader (see toMap()).
  final bool isTeamLeader;

  // The team this responder belongs to (`teams/{teamID}`); empty = no team.
  //
  // READ-ONLY on the client model, like the dispatch lock: written only by
  // the team transactions in FirestoreTeamRepository, which keep it in step
  // with `teams.memberIDs`. Deliberately NOT in toMap(), so an open Edit
  // dialog with a stale copy can never move someone out of (or back into) a
  // team.
  final String teamID;

  // false = a NON-LOGINABLE account: a real responder profile with no Firebase
  // Auth user behind it (document id = auto id, not an auth uid), so it can
  // never sign in, receive credentials, or satisfy isResponder() in
  // firestore.rules. Missing = true, so existing accounts need no backfill.
  //
  // Like [isPartner] it is the discriminator of the profile, chosen once by
  // the createResponder function and never edited, so it is NOT in toMap().
  // What a non-loginable responder can do: join teams. What it cannot: be dispatched as
  // the PRIMARY responder, because nobody could update the response from the
  // field. (A partner officer is the same idea, but only ever pairs.)
  final bool canLogin;

  static const partnerAccountType = 'partner';

  const ResponderModel({
    required this.id,
    required this.responderCode,
    required this.fullName,
    required this.email,
    required this.contactNumber,
    required this.role,
    required this.isActive,
    required this.createdAt,
    this.isAvailable = true,
    this.currentReportID = '',
    this.isOnDuty = true,
    this.assignedAgencyID = '',
    this.assignedAgencyName = '',
    this.isPartner = false,
    this.badgeNumber = '',
    this.rank = '',
    this.unit = '',
    this.isTeamLeader = false,
    this.teamID = '',
    this.canLogin = true,
  });

  /// Sent to an incident: the dispatch transaction locks the responder and
  /// stores the report ([currentReportID]). Released automatically when the
  /// response ends, never by hand.
  /// A real responder profile without a login (see [canLogin]). Partner
  /// officers are separate: they are [isPartner].
  bool get isNonLoginable => !canLogin && !isPartner;

  bool get isOnIncident => !isAvailable && currentReportID.isNotEmpty;

  /// Out of rotation: off duty (switched off by a dispatcher or, later, by the
  /// schedule) and not on an incident. A responder who goes off duty while on
  /// an incident is shown as on an incident until the response ends.
  ///
  /// `!isAvailable` with no report is also off duty: that is how a manual
  /// switch-off was stored before [isOnDuty] existed (see
  /// functions/backfill_is_on_duty.js). A deactivated account is shown as
  /// Inactive instead.
  bool get isOffDuty =>
      isActive && !isOnIncident && (!isOnDuty || !isAvailable);

  /// The one availability state shown and counted everywhere:
  ///
  ///  * [ResponderAvailability.offDuty]: a deactivated account, or one that is
  ///    switched off duty (or, for old data, locked with no report), and not on
  ///    an incident;
  ///  * [ResponderAvailability.onIncident]: sent to an incident and not yet
  ///    released. Checked before the duty switch, so going off duty mid-call
  ///    does not hide the call;
  ///  * [ResponderAvailability.onDuty]: clocked in and free. This is exactly
  ///    [isDispatchable].
  ResponderAvailability get availability {
    if (!isActive) return ResponderAvailability.offDuty;
    if (isOnIncident) return ResponderAvailability.onIncident;
    if (isOnDuty && isAvailable) return ResponderAvailability.onDuty;

    return ResponderAvailability.offDuty;
  }

  /// Can be offered for a dispatch right now: an enabled account that is on
  /// duty and not already out on an incident. The dispatch transaction
  /// re-checks the same rules server-side.
  bool get isDispatchable => isActive && isOnDuty && isAvailable;

  /// "PO2 Juan Dela Cruz" when a rank is set, else just the name. This is the
  /// text stored on a response as `assignedPartnerName`.
  String get partnerLabel => rank.trim().isEmpty ? fullName : '${rank.trim()} $fullName';

  /// What the Responder table shows in its first column: a real responder's
  /// generated code, or a partner's badge number.
  String get codeOrBadge => isPartner ? badgeNumber : responderCode;

  ResponderModel copyWith({
    String? id,
    String? responderCode,
    String? fullName,
    String? email,
    String? contactNumber,
    ResponderRole? role,
    bool? isActive,
    DateTime? createdAt,
    bool? isAvailable,
    String? currentReportID,
    bool? isOnDuty,
    String? assignedAgencyID,
    String? assignedAgencyName,
    bool? isPartner,
    String? badgeNumber,
    String? rank,
    String? unit,
    bool? isTeamLeader,
    String? teamID,
    bool? canLogin,
  }) {
    return ResponderModel(
      id: id ?? this.id,
      responderCode: responderCode ?? this.responderCode,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      contactNumber: contactNumber ?? this.contactNumber,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      isAvailable: isAvailable ?? this.isAvailable,
      currentReportID: currentReportID ?? this.currentReportID,
      isOnDuty: isOnDuty ?? this.isOnDuty,
      assignedAgencyID: assignedAgencyID ?? this.assignedAgencyID,
      assignedAgencyName: assignedAgencyName ?? this.assignedAgencyName,
      isPartner: isPartner ?? this.isPartner,
      badgeNumber: badgeNumber ?? this.badgeNumber,
      rank: rank ?? this.rank,
      unit: unit ?? this.unit,
      isTeamLeader: isTeamLeader ?? this.isTeamLeader,
      teamID: teamID ?? this.teamID,
      canLogin: canLogin ?? this.canLogin,
    );
  }

  Map<String, dynamic> toMap() {
    // NOTE: isAvailable / currentReportID / isOnDuty / assignedAgencyID /
    // assignedAgencyName / accountType / isDummy are deliberately omitted.
    // See the comments above the fields. A partner's editable profile fields
    // are included only for partners, so an account's update never touches
    // them.
    return {
      if (isPartner) ...{
        'badgeNumber': badgeNumber,
        'rank': rank,
        'unit': unit,
      },
      // Never written for a partner: they have no team role.
      if (!isPartner) 'isTeamLeader': isTeamLeader,
      'responderCode': responderCode,
      'fullName': fullName,
      'email': email,
      'contactNumber': contactNumber,
      'role': role.name,
      'isActive': isActive,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory ResponderModel.fromMap(
    Map<String, dynamic> map,
    String id,
  ) {
    return ResponderModel(
      id: id,
      responderCode: map['responderCode'] ?? '',
      fullName: map['fullName'] ?? '',
      email: map['email'] ?? '',
      contactNumber: map['contactNumber'] ?? '',
      role: ResponderRole.values.byName(
        map['role'] ?? 'emt',
      ),
      isActive: map['isActive'] ?? true,
      createdAt: map['createdAt'] != null
          ? (map['createdAt'] as Timestamp).toDate()
          : AppClock.now(),
      // Missing field = available, so existing responders work without a
      // backfill.
      isAvailable: map['isAvailable'] ?? true,
      currentReportID: map['currentReportID'] as String? ?? '',
      // Only an explicit false: missing = on duty, so existing responders work
      // without a backfill.
      isOnDuty: map['isOnDuty'] != false,
      // Missing = a responder created before agencies existed.
      assignedAgencyID: (map['serviceID'] as String?)?.trim().isNotEmpty == true
          ? (map['serviceID'] as String).trim()
          : (map['assignedAgencyID'] as String? ?? ''),
      assignedAgencyName: map['assignedAgencyName'] as String? ?? '',
      isPartner: map['isDummy'] == true ||
          map['accountType'] == ResponderModel.partnerAccountType,
      badgeNumber: map['badgeNumber'] as String? ?? '',
      rank: map['rank'] as String? ?? '',
      unit: map['unit'] as String? ?? '',
      // Missing = not a team leader, so existing responders need no backfill.
      isTeamLeader: map['isTeamLeader'] == true,
      teamID: (map['teamID'] as String?)?.trim() ?? '',
      // Only an explicit false: a missing field is a normal account.
      canLogin: map['canLogin'] != false,
    );
  }
}