import '/enum/emergency_type.dart';
import '/enum/shift_exception_type.dart';
import '/enum/shift_owner_type.dart';
import '/enum/shift_pattern.dart';
import '/models/shift_exception_model.dart';
import '/models/shift_model.dart';

/// Why a schedule change was refused. [message] is plain language for the
/// dispatcher.
class ShiftChangeException implements Exception {
  final String message;

  const ShiftChangeException(this.message);

  @override
  String toString() => message;
}

/// Reads and writes the duty schedule (`shifts`, `shiftExceptions`) of the
/// signed-in dispatcher's department and station.
///
/// This only stores the schedule. Turning it into `responders.isOnDuty` is a
/// separate step (see evaluateDuty).
abstract class ShiftRepository {
  EmergencyType get department;

  /// Live list of this station's shifts.
  Stream<List<ShiftModel>> watchShifts();

  /// Live list of this station's exceptions, oldest date first. [from]
  /// ("yyyy-MM-dd") hides earlier dates; it is filtered on the client so no
  /// composite index is needed.
  Stream<List<ShiftExceptionModel>> watchExceptions({String? from});

  /// Creates a recurring shift for a team or a responder of this station and
  /// returns its id.
  Future<String> createShift({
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
  });

  /// Changes the pattern of a shift. Who owns it never changes: delete it and
  /// create a new one instead.
  Future<void> updateShift(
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
  });

  Future<void> deleteShift(String shiftId);

  /// Adds a one-off exception and returns its id. For a swap use
  /// [createSwap], which writes both sides together.
  Future<String> createException({
    required ShiftOwnerType ownerType,
    required String ownerId,
    required ShiftExceptionType type,
    required String date,
    String startTime = '',
    String endTime = '',
    String note = '',
  });

  /// [fromOwnerId] hands the shift that starts on [date] to [toOwnerId]: the
  /// first gets a swap (off), the second an extra window with [startTime] to
  /// [endTime]. Both are written in one batch. Both owners must be of
  /// [ownerType] and belong to this station.
  Future<void> createSwap({
    required ShiftOwnerType ownerType,
    required String fromOwnerId,
    required String toOwnerId,
    required String date,
    required String startTime,
    required String endTime,
    String note = '',
  });

  Future<void> deleteException(String exceptionId);
}
