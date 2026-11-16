import '/models/report_model.dart';

/// Prank appeals, from the Super Admin's side. The flags themselves are set
/// by the setReportPrankFlag Cloud Function; this only reads them and lifts a
/// lock.
abstract class PrankAppealRepository {
  /// Live list of the reports flagged as a prank that [uid] sent.
  Stream<List<ReportModel>> watchFlaggedReports(String uid);

  /// Unlocks the account with the one client update firestore.rules allows
  /// (a Super Admin, on an account locked for prank reports): unlocks it,
  /// clears the warning and strike count, and stamps `prankStrikeResetAt`
  /// with the server time so earlier flags stay on record but no longer
  /// count. FirebaseException propagates so the ViewModel can read `.code`.
  Future<void> liftLock(String uid);
}
