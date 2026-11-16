import '/enum/emergency_type.dart';
import '/models/responder_credentials.dart';
import '/models/responder_model.dart';

/// Why an availability change was refused. [message] is plain language for the
/// dispatcher.
class AvailabilityChangeException implements Exception {
  final String message;

  const AvailabilityChangeException(this.message);

  @override
  String toString() => message;
}

/// Why a responder cannot be deactivated right now.
enum DeactivationBlock {
  /// They are handling an emergency (an open response is assigned to them).
  onIncident,

  /// They are the only active responder left at this station, so deactivating
  /// them would leave nobody who can be sent to an incident.
  soleActiveResponder,
}

/// Thrown by [DispatchRepository.deactivateResponder] when the guard refuses.
class DeactivationBlockedException implements Exception {
  final DeactivationBlock reason;

  const DeactivationBlockedException(this.reason);

  @override
  String toString() => 'Deactivation blocked: ${reason.name}';
}

abstract class DispatchRepository {
  EmergencyType get department;

  Future<List<ResponderModel>> getResponders();

  /// Live view of the department's responders (accounts and partners): emits
  /// again whenever any of them changes, so the Responders tab never shows a
  /// stale availability.
  Stream<List<ResponderModel>> watchResponders();

  /// Sets `responders/{id}.isOnDuty` (the manual On Duty / Off Duty switch)
  /// inside a transaction that re-reads the responder first. This never
  /// touches the dispatch lock (`isAvailable` / `currentReportID`), except
  /// that switching ON also clears a legacy switch-off that was stored as
  /// `isAvailable: false`.
  /// Throws [AvailabilityChangeException] with a message for the dispatcher
  /// when it must not change: the account is inactive, the responder is out
  /// on an incident (that lock belongs to the dispatch flow), or the
  /// responder is not in this dispatcher's department or station.
  Future<void> setResponderDuty(String id, {required bool isOnDuty});

  /// Creates the responder and returns their sign-in details. The first
  /// password is [temporaryPassword] when given (the dispatcher typed or
  /// generated one), otherwise the `createResponder` Cloud Function generates
  /// one. It is only available in this return value.
  ///
  /// A NON-LOGINABLE responder ([ResponderModel.canLogin] false) is created
  /// as a profile only: no Firebase Auth user, no password and no credentials
  /// email, so this returns null for it.
  Future<ResponderCredentials?> addResponder(
    ResponderModel responder, {
    String? temporaryPassword,
  });

  /// Creates a non-login partner officer profile (police buddy system) via
  /// the `createPartnerOfficer` Cloud Function and returns its id. No Auth
  /// account is created and nothing is emailed. The station is inherited from
  /// the signed-in dispatcher on the server.
  Future<String> addPartnerOfficer(ResponderModel partner);

  Future<void> updateResponder(ResponderModel responder);

  /// Whether [responderId] may be deactivated now. Reads fresh data (not the
  /// table's copy): null = allowed, otherwise the reason it is not. A partner
  /// officer is only checked for being on an incident.
  Future<DeactivationBlock?> checkDeactivation(String responderId);

  /// Deactivates the account, but only if [checkDeactivation] allows it, and
  /// re-checks the incident lock inside the write. Throws
  /// [DeactivationBlockedException] when refused.
  Future<void> deactivateResponder(String responderId);

  Future<void> activateResponder(String id);

}