import 'package:firebase_auth/firebase_auth.dart';

/// Plain-language text for a failed sign-in. Never the raw Firebase message
/// ("Firebase: Error (auth/...)"), and never a hint about WHICH half of the
/// credentials was wrong: "no user with that email" would let anyone find out
/// which addresses have an account, so those cases all read the same.
String signInErrorMessage(FirebaseAuthException error) {
  switch (error.code) {
    case 'invalid-email':
      return 'That email address is not valid. Check it and try again.';

    // Several codes, one message on purpose (account enumeration).
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
      return 'Incorrect email or password. Check them and try again.';

    case 'user-disabled':
      return 'This account has been disabled. Please contact a Super Admin.';

    case 'too-many-requests':
      return 'Too many failed attempts. Please wait a few minutes and try '
          'again.';

    case 'network-request-failed':
      return 'No internet connection. Check your connection and try again.';

    case 'operation-not-allowed':
      return 'Email sign-in is turned off for this system. Please contact a '
          'Super Admin.';

    default:
      return 'Sign-in failed. Please try again.';
  }
}

/// True for a refused password (wrong, or no such account: Firebase answers
/// both the same way). Only these count toward a lockout. A network problem,
/// a disabled account or Firebase's own throttling is not a wrong guess.
bool isCredentialFailure(FirebaseAuthException error) {
  switch (error.code) {
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
      return true;
    default:
      return false;
  }
}

class AuthProfileException implements Exception {
  final String message;

  const AuthProfileException(this.message);

  @override
  String toString() => message;
}

/// Shown when a public user (citizen / reporter) tries to use the web
/// dispatch dashboard.
const kWebAccessDeniedMessage =
    'Only dispatchers and admins are allowed to sign in.';
