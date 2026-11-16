import 'package:cloud_functions/cloud_functions.dart';

/// What the sign-in page needs to know on first load.
class BootstrapStatus {
  /// True while no Super Admin exists: the page shows ONLY the registration
  /// form.
  final bool needsSetup;

  /// True when the server was deployed with BOOTSTRAP_SETUP_KEY, so the form
  /// must also ask for that key.
  final bool requiresSetupKey;

  const BootstrapStatus({
    required this.needsSetup,
    required this.requiresSetupKey,
  });

  /// The safe answer when the check cannot be made: behave as a normal
  /// system, so a network problem can never put the registration form in
  /// front of someone on a system that already has a Super Admin.
  static const ready = BootstrapStatus(needsSetup: false, requiresSetupKey: false);
}

/// First-run setup, through Cloud Functions. The page cannot read
/// `superAdmins` itself (firestore.rules allow only the owner), so the
/// Admin-SDK functions answer for it. See functions/bootstrap.js.
class BootstrapRepository {
  final FirebaseFunctions _functions;

  BootstrapRepository({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  /// Whether a Super Admin exists yet. Never throws for "no": on any failure
  /// the caller gets an error and should treat it as [BootstrapStatus.ready].
  Future<BootstrapStatus> getStatus() async {
    final result = await _functions.httpsCallable('getBootstrapStatus').call();
    final data = Map<String, dynamic>.from(result.data as Map);

    return BootstrapStatus(
      needsSetup: data['needsSetup'] == true,
      requiresSetupKey: data['requiresSetupKey'] == true,
    );
  }

  /// Registers the first Super Admin. The server creates the account, saves
  /// the profile and emails the login code and password to [email] and a
  /// separate copy to [backupEmail]. Throws a
  /// [FirebaseFunctionsException] whose message is safe to show.
  Future<void> registerFirstSuperAdmin({
    required String fullName,
    required String email,
    required String contactNumber,
    required String backupEmail,
    String? setupKey,
  }) async {
    await _functions.httpsCallable('registerFirstSuperAdmin').call({
      'fullName': fullName,
      'email': email,
      'contactNumber': contactNumber,
      'backupEmail': backupEmail,
      if (setupKey != null && setupKey.isNotEmpty) 'setupKey': setupKey,
    });
  }

  /// Step 1 of handing the account over: emails a 6-digit code to the
  /// recovery contact. The answer is the same for any address, so it never
  /// shows whether [backupEmail] is registered.
  Future<void> requestSuccessionCode(String backupEmail) async {
    await _functions.httpsCallable('requestSuperAdminSuccession').call({
      'backupEmail': backupEmail,
    });
  }

  /// Step 2: checks the code and hands the Super Admin account to a new
  /// person. The old Super Admin loses access. Throws a
  /// [FirebaseFunctionsException] whose message is safe to show.
  Future<void> completeSuccession({
    required String backupEmail,
    required String code,
    required String fullName,
    required String email,
    required String contactNumber,
    required String newBackupEmail,
  }) async {
    await _functions.httpsCallable('completeSuperAdminSuccession').call({
      'backupEmail': backupEmail,
      'code': code,
      'fullName': fullName,
      'email': email,
      'contactNumber': contactNumber,
      'newBackupEmail': newBackupEmail,
    });
  }
}
