import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/shift_exception_model.dart';
import '/models/shift_model.dart';
import '/repositories/firestore_shift_repository.dart';
import '/repositories/shift_repository.dart';
import 'auth_provider.dart';

final shiftRepositoryProvider = Provider<ShiftRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) return null;

  return FirestoreShiftRepository(
    department: dispatcher.department,
    agencyId: dispatcher.assignedAgencyID,
  );
});

/// Live weekly shifts of the signed-in dispatcher's station.
final shiftsProvider = StreamProvider.autoDispose<List<ShiftModel>>((ref) {
  final repository = ref.watch(shiftRepositoryProvider);

  if (repository == null) return Stream.value(const <ShiftModel>[]);

  return repository.watchShifts();
});

/// Live one-off exceptions of the signed-in dispatcher's station.
final shiftExceptionsProvider =
    StreamProvider.autoDispose<List<ShiftExceptionModel>>((ref) {
  final repository = ref.watch(shiftRepositoryProvider);

  if (repository == null) return Stream.value(const <ShiftExceptionModel>[]);

  return repository.watchExceptions();
});
