import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/providers/auth_provider.dart';

/// The notifications currently sliding in from the top of the Super Admin
/// dashboard. Session-only: this is just what is on screen right now. The
/// bell keeps the history (see adminBellItemsProvider).
final adminBannerProvider =
    NotifierProvider<AdminBannerNotifier, List<AdminNotification>>(
  AdminBannerNotifier.new,
);

class AdminBannerNotifier extends Notifier<List<AdminNotification>> {
  /// Older banners are dropped when more than this arrive together.
  static const maxVisible = 3;

  @override
  List<AdminNotification> build() {
    // A different Super Admin signing in never inherits banners.
    ref.watch(authProvider.select((s) => s.admin?.uid));

    return const [];
  }

  void show(AdminNotification notification) {
    if (state.any((n) => n.id == notification.id)) return;

    final next = [...state, notification];
    state = next.length > maxVisible
        ? next.sublist(next.length - maxVisible)
        : next;
  }

  void dismiss(String id) {
    state = [
      for (final n in state)
        if (n.id != id) n,
    ];
  }
}
