import '/models/user_model.dart';

class SessionState {
  final bool isLoading;
  final UserModel? user;
  final String? error;

  const SessionState({
    this.isLoading = true,
    this.user,
    this.error,
  });

  SessionState copyWith({
    bool? isLoading,
    UserModel? user,
    String? error,
  }) {
    return SessionState(
      isLoading: isLoading ?? this.isLoading,
      user: user ?? this.user,
      error: error,
    );
  }
}