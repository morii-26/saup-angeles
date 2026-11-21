import '/models/prank_restriction.dart';
import '/models/reporter_account.dart';
import '/models/reporter_match.dart';
import '/models/reporter_snapshot.dart';
import '/models/reporters_model.dart';

abstract class ReporterRepository {
  Future<Map<String, ReportersModel>> getReporters();

  /// Finds the `users` account whose `contactNumber` equals any of
  /// [numberVariants] (the same number in the formats it might be stored in).
  /// Returns null when there is no match.
  Future<ReporterMatch?> findByContactNumber(Set<String> numberVariants);

  /// Autocomplete for the Log SMS Report form: accounts whose name matches
  /// [query] (any order of first / last name). Name only: the user ID is never
  /// searched. Returns at most [limit] matches; [] for a query under 2 chars.
  Future<List<ReporterMatch>> searchReporters(String query, {int limit = 8});

  /// Live, lightweight list of every `users` account (ID, name, contact
  /// number, review state only). The Log SMS Report form searches it locally
  /// by name; the ID rides along only so a picked reporter can be linked, and
  /// it updates by itself when an account is created or changes.
  Stream<List<ReporterMatch>> watchReporterDirectory();

  /// Live list of the accounts whose online reporting is banned, suspended or
  /// locked for prank reports. A suspension that has already ended can still
  /// appear in it; check [PrankRestriction.isActiveAt] with the current time.
  /// Dispatchers use it to hold those reporters' reports out of Live Incidents
  /// and Reports (nothing is written to the reports).
  Stream<List<PrankRestriction>> watchPrankRestrictions();

  /// Live view of the `users/{userId}` account for the Report Details dialog:
  /// its verification status and profile picture. Emits null when there is no
  /// such account (a guest or SMS reporter, or a deleted user). A document with
  /// a missing or unknown status reads as pending.
  Stream<ReporterAccount?> watchReporterAccount(String userId);

  /// Live view of the profile copy locked when [userId]'s account was last
  /// approved (`users/{userId}/verifiedSnapshots`, source `verification` or
  /// `legacy`), including the frozen profile picture. Later profile edits add
  /// newer snapshots but are not what the Super Admin approved, so they are
  /// skipped. Emits null when the account was never approved or has none.
  Stream<ReporterSnapshot?> watchApprovedSnapshot(String userId);
}