import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/shift_exception_type.dart';
import '/enum/shift_owner_type.dart';
import '/enum/shift_pattern.dart';
import '/providers/shift_repository_provider.dart';
import '/repositories/shift_repository.dart';

/// What the Schedule tab's dialogs call. Every method returns null on success
/// or a plain-language message for the dispatcher, like the other view models,
/// so a dialog can show it inline.
class ScheduleActions {
  final ShiftRepository _repository;

  const ScheduleActions(this._repository);

  static const _fallback = 'Could not save the schedule. Please try again.';

  Future<String?> _run(Future<void> Function() action) async {
    try {
      await action();

      return null;
    } on ShiftChangeException catch (e) {
      return e.message;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        return 'You do not have permission to change this schedule.';
      }

      return _fallback;
    } catch (_) {
      return _fallback;
    }
  }

  Future<String?> createShift({
    required ShiftOwnerType ownerType,
    required String ownerId,
    required List<int> daysOfWeek,
    required String startTime,
    required String endTime,
    String effectiveFrom = '',
    String effectiveUntil = '',
    ShiftPattern pattern = ShiftPattern.weekly,
    int cycleLengthDays = 0,
    List<int> cycleWorkDays = const [],
    String cycleStartDate = '',
  }) {
    return _run(
      () => _repository.createShift(
        ownerType: ownerType,
        ownerId: ownerId,
        daysOfWeek: daysOfWeek,
        startTime: startTime,
        endTime: endTime,
        effectiveFrom: effectiveFrom,
        effectiveUntil: effectiveUntil,
        pattern: pattern,
        cycleLengthDays: cycleLengthDays,
        cycleWorkDays: cycleWorkDays,
        cycleStartDate: cycleStartDate,
      ),
    );
  }

  Future<String?> updateShift(
    String shiftId, {
    required List<int> daysOfWeek,
    required String startTime,
    required String endTime,
    String effectiveFrom = '',
    String effectiveUntil = '',
    ShiftPattern pattern = ShiftPattern.weekly,
    int cycleLengthDays = 0,
    List<int> cycleWorkDays = const [],
    String cycleStartDate = '',
  }) {
    return _run(
      () => _repository.updateShift(
        shiftId,
        daysOfWeek: daysOfWeek,
        startTime: startTime,
        endTime: endTime,
        effectiveFrom: effectiveFrom,
        effectiveUntil: effectiveUntil,
        pattern: pattern,
        cycleLengthDays: cycleLengthDays,
        cycleWorkDays: cycleWorkDays,
        cycleStartDate: cycleStartDate,
      ),
    );
  }

  Future<String?> deleteShift(String shiftId) {
    return _run(() => _repository.deleteShift(shiftId));
  }

  Future<String?> createException({
    required ShiftOwnerType ownerType,
    required String ownerId,
    required ShiftExceptionType type,
    required String date,
    String startTime = '',
    String endTime = '',
    String note = '',
  }) {
    return _run(
      () => _repository.createException(
        ownerType: ownerType,
        ownerId: ownerId,
        type: type,
        date: date,
        startTime: startTime,
        endTime: endTime,
        note: note,
      ),
    );
  }

  Future<String?> createSwap({
    required ShiftOwnerType ownerType,
    required String fromOwnerId,
    required String toOwnerId,
    required String date,
    required String startTime,
    required String endTime,
    String note = '',
  }) {
    return _run(
      () => _repository.createSwap(
        ownerType: ownerType,
        fromOwnerId: fromOwnerId,
        toOwnerId: toOwnerId,
        date: date,
        startTime: startTime,
        endTime: endTime,
        note: note,
      ),
    );
  }

  /// Deletes each id in order. A swap is two documents (the giver's swap and
  /// the cover's extra), so the Schedule tab passes both ids and the pair
  /// never ends up half removed because of a missed click.
  Future<String?> deleteExceptions(List<String> exceptionIds) {
    return _run(() async {
      for (final id in exceptionIds) {
        await _repository.deleteException(id);
      }
    });
  }
}

final scheduleActionsProvider = Provider<ScheduleActions?>((ref) {
  final repository = ref.watch(shiftRepositoryProvider);

  if (repository == null) return null;

  return ScheduleActions(repository);
});
