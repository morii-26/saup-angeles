import '/models/report_model.dart';

/// Prank appeals, from the Super Admin's side. The flags themselves are set
/// by the setReportPrankFlag Cloud Function; this only reads them and lifts a
/// lock.
abstract class PrankAppealRepository {
  /// Live list of EVERY report [uid] sent, flagged or not, newest first.
  /// While the account is suspended these are held out of the dispatchers'
  /// Live Incidents and Reports tables (a view filter only: their status and
  /// responses are untouched), so this is where they are reviewed.
  Stream<List<ReportModel>> watchReportsByUser(String uid);

  /// Unlocks the account with the one client update firestore.rules allows
  /// (a Super Admin, on an account locked for prank reports): unlocks it,
  /// clears the warning and strike count, and stamps `prankStrikeResetAt`
  /// with the server time so earlier flags stay on record but no longer
  /// count. FirebaseException propagates so the ViewModel can read `.code`.
  Future<void> liftLock(String uid);
}
