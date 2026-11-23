import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/prank_dispute_status.dart';
import '/providers/admin/prank_dispute_provider.dart';
import '/providers/auth_provider.dart';

class PrankDisputeReviewState {
  final bool isSaving;
  final String? errorMessage;

  const PrankDisputeReviewState({this.isSaving = false, this.errorMessage});
}

/// A Dispatcher's decision on a prank dispute. Writes the decision, the review
/// note, the time and the reviewer's name; the mobile `onPrankDisputeResolved`
/// Cloud Function then un-flags the report on approval, so the report and the
/// sender's pending reports return to Live Incidents and Reports through the
/// live report stream (nothing is moved by hand here).
class PrankDisputeReviewViewModel extends Notifier<PrankDisputeReviewState> {
  @override
  PrankDisputeReviewState build() => const PrankDisputeReviewState();

  /// Returns true when the decision was saved. [note] is required.
  Future<bool> decide(
    String reportId, {
    required bool approve,
    required String note,
  }) async {
    if (state.isSaving) return false;

    final dispatcher = ref.read(currentDispatcherProvider);

    if (dispatcher == null) {
      state = const PrankDisputeReviewState(errorMessage: 'Not signed in.');
      return false;
    }

    if (note.trim().isEmpty) {
      state = const PrankDisputeReviewState(
        errorMessage: 'Please write a review note.',
      );
      return false;
    }

    state = const PrankDisputeReviewState(isSaving: true);

    try {
      await ref.read(prankDisputeRepositoryProvider).decideAsDispatcher(
            reportId,
            decision: approve
                ? PrankDisputeStatusEnum.approved
                : PrankDisputeStatusEnum.rejected,
            note: note,
            reviewerName: dispatcher.fullName,
          );

      state = const PrankDisputeReviewState();
      return true;
    } on FirebaseException catch (e) {
      debugPrint('[PRANK DISPUTE] ${e.code}: ${e.message}');

      state = PrankDisputeReviewState(
        errorMessage: e.code == 'permission-denied'
            ? 'This dispute was already decided, or you are not allowed to '
                'decide it.'
            : 'Could not save the decision. Please try again.',
      );
      return false;
    } catch (e, st) {
      debugPrint('[PRANK DISPUTE] unexpected: $e\n$st');

      state = const PrankDisputeReviewState(
        errorMessage: 'Could not save the decision. Please try again.',
      );
      return false;
    }
  }

  void clearError() {
    if (state.errorMessage != null) state = const PrankDisputeReviewState();
  }
}

final prankDisputeReviewProvider = NotifierProvider.autoDispose<
    PrankDisputeReviewViewModel, PrankDisputeReviewState>(
  PrankDisputeReviewViewModel.new,
);
