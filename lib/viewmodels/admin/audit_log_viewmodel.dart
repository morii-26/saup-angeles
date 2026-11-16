import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/audit_log_provider.dart';
import '/state/admin/audit_log_state.dart';

class AuditLogViewModel extends Notifier<AuditLogState> {
  @override
  AuditLogState build() => const AuditLogState();

  // Every filter change returns to page 1.

  void setCategory(String? category) =>
      state = state.copyWith(category: category, action: null, page: 0);

  void setAction(String? action) =>
      state = state.copyWith(action: action, page: 0);

  void setActorType(String? actorType) =>
      state = state.copyWith(actorType: actorType, page: 0);

  void setSource(String? source) =>
      state = state.copyWith(source: source, page: 0);

  void setWindow(AuditTimeWindow window) =>
      state = state.copyWith(window: window, page: 0);

  void setQuery(String query) => state = state.copyWith(query: query, page: 0);

  void clearFilters() => state = const AuditLogState();

  void next() {
    final total = ref.read(filteredAuditLogsProvider).length;
    final pages = max(1, (total / state.pageSize).ceil());

    if (state.page < pages - 1) state = state.copyWith(page: state.page + 1);
  }

  void previous() {
    if (state.page > 0) state = state.copyWith(page: state.page - 1);
  }
}
