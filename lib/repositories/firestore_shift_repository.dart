import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/enum/shift_exception_type.dart';
import '/enum/shift_owner_type.dart';
import '/enum/shift_pattern.dart';
import '/models/shift_exception_model.dart';
import '/models/shift_model.dart';
import '/utils/schedule_time.dart';
import '/utils/shift_validation.dart';
import 'shift_repository.dart';

class FirestoreShiftRepository implements ShiftRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  @override
  final EmergencyType department;

  /// The signed-in dispatcher's station. Empty only for dispatchers created
  /// before stations existed; those fall back to department-wide, like the
  /// team and responder tables.
  final String agencyId;

  FirestoreShiftRepository({
    required this.department,
    this.agencyId = '',
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _shifts =>
      _firestore.collection('shifts');

  CollectionReference<Map<String, dynamic>> get _exceptions =>
      _firestore.collection('shiftExceptions');

  String get _uid => _auth.currentUser?.uid ?? '';

  //--------------------------------------------------------------------------
  // SCOPE CHECKS (firestore.rules enforce the same on the server)
  //--------------------------------------------------------------------------

  String _stationOf(Map<String, dynamic> data) {
    final service = (data['serviceID'] as String?)?.trim() ?? '';

    if (service.isNotEmpty) return service;

    return ((data['assignedAgencyID'] as String?) ?? '').trim();
  }

  void _requireInScope(Map<String, dynamic>? data, String what) {
    if (data == null) {
      throw ShiftChangeException('This $what no longer exists.');
    }

    if (data['department'] != department.name) {
      throw ShiftChangeException(
        'You can only manage the schedule of your own department.',
      );
    }

    if (agencyId.isNotEmpty && _stationOf(data) != agencyId) {
      throw ShiftChangeException(
        'You can only manage the schedule of your own station.',
      );
    }
  }

  /// The team or responder a shift belongs to must exist and be in this
  /// dispatcher's department and station. Partner officers can own shifts too.
  Future<void> _requireOwnerInScope(
    ShiftOwnerType ownerType,
    String ownerId,
  ) async {
    if (ownerId.trim().isEmpty) {
      throw const ShiftChangeException('Pick a team or a responder.');
    }

    final collection = ownerType == ShiftOwnerType.team
        ? _firestore.collection('teams')
        : _firestore.collection('responders');
    final what = ownerType == ShiftOwnerType.team ? 'team' : 'responder';
    final snapshot = await collection.doc(ownerId).get();

    _requireInScope(snapshot.data(), what);
  }

  //--------------------------------------------------------------------------
  // WATCH
  //--------------------------------------------------------------------------

  Query<Map<String, dynamic>> _scoped(
    CollectionReference<Map<String, dynamic>> collection,
  ) {
    Query<Map<String, dynamic>> query =
        collection.where('department', isEqualTo: department.name);

    // Equality filters only, so no composite index is needed.
    if (agencyId.isNotEmpty) {
      query = query.where('serviceID', isEqualTo: agencyId);
    }

    return query;
  }

  @override
  Stream<List<ShiftModel>> watchShifts() {
    return _scoped(_shifts).snapshots().map((snapshot) {
      final shifts = <ShiftModel>[];

      for (final doc in snapshot.docs) {
        try {
          shifts.add(ShiftModel.fromMap(doc.data(), doc.id));
        } catch (e) {
          // One malformed document must not blank the whole schedule.
          debugPrint('[SHIFTS] Skipped ${doc.id}: $e');
        }
      }

      shifts.sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

      return shifts;
    });
  }

  @override
  Stream<List<ShiftExceptionModel>> watchExceptions({String? from}) {
    return _scoped(_exceptions).snapshots().map((snapshot) {
      final exceptions = <ShiftExceptionModel>[];

      for (final doc in snapshot.docs) {
        try {
          final exception = ShiftExceptionModel.fromMap(doc.data(), doc.id);

          if (from != null && exception.date.compareTo(from) < 0) continue;

          exceptions.add(exception);
        } catch (e) {
          debugPrint('[SHIFT EXCEPTIONS] Skipped ${doc.id}: $e');
        }
      }

      exceptions.sort((a, b) => a.date.compareTo(b.date));

      return exceptions;
    });
  }

  //--------------------------------------------------------------------------
  // SHIFTS
  //--------------------------------------------------------------------------

  List<int> _cleanDays(List<int> days) => days.toSet().toList()..sort();

  /// How the shift repeats, as stored. Only the fields of the chosen pattern
  /// carry values; the other pattern's fields are emptied so an edited shift
  /// never keeps stale ones.
  Map<String, dynamic> _patternFields({
    required ShiftPattern pattern,
    required List<int> daysOfWeek,
    required int cycleLengthDays,
    required List<int> cycleWorkDays,
    required String cycleStartDate,
  }) {
    final isCycle = pattern == ShiftPattern.cycle;

    return {
      'pattern': pattern.name,
      'daysOfWeek': isCycle ? <int>[] : _cleanDays(daysOfWeek),
      'cycleLengthDays': isCycle ? cycleLengthDays : 0,
      'cycleWorkDays': isCycle ? _cleanDays(cycleWorkDays) : <int>[],
      'cycleStartDate': isCycle ? cycleStartDate.trim() : '',
    };
  }

  @override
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
  }) async {
    final problem = validateShiftInput(
      daysOfWeek: daysOfWeek,
      startTime: startTime,
      endTime: endTime,
      effectiveFrom: effectiveFrom,
      effectiveUntil: effectiveUntil,
      pattern: pattern,
      cycleLengthDays: cycleLengthDays,
      cycleWorkDays: cycleWorkDays,
      cycleStartDate: cycleStartDate,
    );

    if (problem != null) throw ShiftChangeException(problem);

    await _requireOwnerInScope(ownerType, ownerId);

    final ref = _shifts.doc();

    await ref.set({
      'department': department.name,
      'serviceID': agencyId,
      'ownerType': ownerType.name,
      'ownerID': ownerId.trim(),
      ..._patternFields(
        pattern: pattern,
        daysOfWeek: daysOfWeek,
        cycleLengthDays: cycleLengthDays,
        cycleWorkDays: cycleWorkDays,
        cycleStartDate: cycleStartDate,
      ),
      'startTime': startTime.trim(),
      'endTime': endTime.trim(),
      'timezone': defaultScheduleTimezone,
      'effectiveFrom': effectiveFrom.trim(),
      'effectiveUntil': effectiveUntil.trim(),
      'createdBy': _uid,
      'createdAt': FieldValue.serverTimestamp(),
    });

    return ref.id;
  }

  @override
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
  }) async {
    final problem = validateShiftInput(
      daysOfWeek: daysOfWeek,
      startTime: startTime,
      endTime: endTime,
      effectiveFrom: effectiveFrom,
      effectiveUntil: effectiveUntil,
      pattern: pattern,
      cycleLengthDays: cycleLengthDays,
      cycleWorkDays: cycleWorkDays,
      cycleStartDate: cycleStartDate,
    );

    if (problem != null) throw ShiftChangeException(problem);

    final ref = _shifts.doc(shiftId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      _requireInScope(snapshot.data(), 'shift');

      tx.update(ref, {
        ..._patternFields(
          pattern: pattern,
          daysOfWeek: daysOfWeek,
          cycleLengthDays: cycleLengthDays,
          cycleWorkDays: cycleWorkDays,
          cycleStartDate: cycleStartDate,
        ),
        'startTime': startTime.trim(),
        'endTime': endTime.trim(),
        'effectiveFrom': effectiveFrom.trim(),
        'effectiveUntil': effectiveUntil.trim(),
        'updatedBy': _uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> deleteShift(String shiftId) async {
    final ref = _shifts.doc(shiftId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      // Already gone (another dispatcher deleted it): nothing to do.
      if (!snapshot.exists) return;

      _requireInScope(snapshot.data(), 'shift');

      tx.delete(ref);
    });
  }

  //--------------------------------------------------------------------------
  // EXCEPTIONS
  //--------------------------------------------------------------------------

  Map<String, dynamic> _exceptionData({
    required ShiftOwnerType ownerType,
    required String ownerId,
    required ShiftExceptionType type,
    required String date,
    required String startTime,
    required String endTime,
    required String note,
    String swapWithOwnerId = '',
  }) {
    // Only the times the type uses are stored.
    final usesStart = type == ShiftExceptionType.extra ||
        (type == ShiftExceptionType.swap && startTime.trim().isNotEmpty);
    final usesEnd = type == ShiftExceptionType.extra ||
        type == ShiftExceptionType.overtime ||
        (type == ShiftExceptionType.swap && endTime.trim().isNotEmpty);

    return {
      'department': department.name,
      'serviceID': agencyId,
      'ownerType': ownerType.name,
      'ownerID': ownerId.trim(),
      'date': date.trim(),
      'type': type.name,
      'startTime': usesStart ? startTime.trim() : '',
      'endTime': usesEnd ? endTime.trim() : '',
      'swapWithOwnerID': swapWithOwnerId.trim(),
      'note': note.trim(),
      'createdBy': _uid,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  @override
  Future<String> createException({
    required ShiftOwnerType ownerType,
    required String ownerId,
    required ShiftExceptionType type,
    required String date,
    String startTime = '',
    String endTime = '',
    String note = '',
  }) async {
    if (type == ShiftExceptionType.swap) {
      throw const ShiftChangeException(
        'Use a swap between two owners, not a single exception.',
      );
    }

    final problem = validateExceptionInput(
      type: type,
      date: date,
      startTime: startTime,
      endTime: endTime,
    );

    if (problem != null) throw ShiftChangeException(problem);

    await _requireOwnerInScope(ownerType, ownerId);

    final ref = _exceptions.doc();

    await ref.set(
      _exceptionData(
        ownerType: ownerType,
        ownerId: ownerId,
        type: type,
        date: date,
        startTime: startTime,
        endTime: endTime,
        note: note,
      ),
    );

    return ref.id;
  }

  @override
  Future<void> createSwap({
    required ShiftOwnerType ownerType,
    required String fromOwnerId,
    required String toOwnerId,
    required String date,
    required String startTime,
    required String endTime,
    String note = '',
  }) async {
    if (fromOwnerId.trim() == toOwnerId.trim()) {
      throw const ShiftChangeException(
        'Pick two different owners for a swap.',
      );
    }

    // The covering side is an extra window, so it needs real times.
    final problem = validateExceptionInput(
      type: ShiftExceptionType.extra,
      date: date,
      startTime: startTime,
      endTime: endTime,
    );

    if (problem != null) throw ShiftChangeException(problem);

    await _requireOwnerInScope(ownerType, fromOwnerId);
    await _requireOwnerInScope(ownerType, toOwnerId);

    final batch = _firestore.batch();

    batch.set(
      _exceptions.doc(),
      _exceptionData(
        ownerType: ownerType,
        ownerId: fromOwnerId,
        type: ShiftExceptionType.swap,
        date: date,
        startTime: startTime,
        endTime: endTime,
        note: note,
        swapWithOwnerId: toOwnerId,
      ),
    );

    batch.set(
      _exceptions.doc(),
      _exceptionData(
        ownerType: ownerType,
        ownerId: toOwnerId,
        type: ShiftExceptionType.extra,
        date: date,
        startTime: startTime,
        endTime: endTime,
        note: note,
        swapWithOwnerId: fromOwnerId,
      ),
    );

    await batch.commit();
  }

  @override
  Future<void> deleteException(String exceptionId) async {
    final ref = _exceptions.doc(exceptionId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      if (!snapshot.exists) return;

      _requireInScope(snapshot.data(), 'exception');

      tx.delete(ref);
    });
  }
}
