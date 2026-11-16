import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/providers/filtered_available_responders_provider.dart';
import '/providers/responder_assignment_provider.dart';

/// One page of the search-filtered available responders, plus what the
/// dialog's footer needs. Mirrors ReportPage in report_pagination_viewmodel.
class ResponderPage {
  final List<ResponderModel> items;
  final int currentPage; // zero-based
  final int totalPages;
  final int totalItems;
  final int startIndex; // 1-based, 0 when empty
  final int endIndex;

  const ResponderPage({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.startIndex,
    required this.endIndex,
  });

  bool get hasPrevious => currentPage > 0;
  bool get hasNext => currentPage < totalPages - 1;
}

/// Current page of available responders for the dispatch dialog.
final availableRespondersPageProvider = Provider<ResponderPage>((ref) {
  final all = ref.watch(filteredAvailableRespondersProvider);
  final requestedPage = ref.watch(
    responderAssignmentProvider.select((s) => s.currentPage),
  );
  final pageSize = ref.watch(
    responderAssignmentProvider.select((s) => s.pageSize),
  );

  final totalPages = max(1, (all.length / pageSize).ceil());

  // Clamp: the list is live, so someone being dispatched elsewhere can
  // shrink it while the dispatcher is on the last page.
  final page = requestedPage.clamp(0, totalPages - 1);

  final start = page * pageSize;
  final end = min(start + pageSize, all.length);

  return ResponderPage(
    items: all.sublist(start, end),
    currentPage: page,
    totalPages: totalPages,
    totalItems: all.length,
    startIndex: all.isEmpty ? 0 : start + 1,
    endIndex: end,
  );
});