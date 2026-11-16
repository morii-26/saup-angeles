// import 'package:firebase_auth/firebase_auth.dart';
import '/models/admin/admin_model.dart';
import '/models/user_model.dart';

class AuthState {
  final bool isLoading;
  final bool isInitialized;
  final UserModel? user;

  /// Set instead of [user] when the signed-in account is a Super Admin.
  final AdminModel? admin;

  bool get isSuperAdmin => admin != null;

  const AuthState({
    this.isLoading = false,
    this.isInitialized = false,
    this.user,
    this.admin,
  });

  AuthState copyWith({
    bool? isLoading,
    bool? isInitialized,
    UserModel? user,
    AdminModel? admin,
    bool clearUser = false,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      isInitialized: isInitialized ?? this.isInitialized,
      user: clearUser ? null : (user ?? this.user),
      admin: clearUser ? null : (admin ?? this.admin),
    );
  }
}
