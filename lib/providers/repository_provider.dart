import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/dispatch_repository.dart';
import '../repositories/firestore_dispatch_repository.dart';
import 'auth_provider.dart';

final dispatchRepositoryProvider =
    Provider<DispatchRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) {
    return null;
  }

  return FirestoreDispatchRepository(
    department: dispatcher.department,
  );
});