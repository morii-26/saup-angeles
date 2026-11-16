import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/utils/dashboard_tabs.dart';

/// The selected sidebar tab (see [DashboardTabs]). Lives in a provider, not
/// in the shell's widget state, so any view (e.g. the home tab's "View All")
/// can switch tabs.
class DashboardNavigationViewModel extends Notifier<int> {
  @override
  int build() {
    // Watching the signed-in user resets the tab to Home whenever they
    // change (logout / login), so the next person never lands on the
    // previous person's last tab.
    ref.watch(currentDispatcherProvider.select((d) => d?.uid));

    return DashboardTabs.home;
  }

  void select(int index) {
    if (index == state) return;
    state = index;
  }
}