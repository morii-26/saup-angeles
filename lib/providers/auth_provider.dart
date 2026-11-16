import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/auth/auth_service.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../state/auth_state.dart';
import '../models/user_model.dart';

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService();
});

final authProvider = NotifierProvider<AuthViewModel, AuthState>(
  AuthViewModel.new,
);

final currentDispatcherProvider = Provider<UserModel?>((ref) {
  return ref.watch(authProvider).user;
});

final authStateChangesProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges();
});
