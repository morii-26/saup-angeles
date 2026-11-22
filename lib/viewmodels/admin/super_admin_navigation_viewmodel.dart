import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/admin_access_provider.dart';
import '/providers/auth_provider.dart';
import '/utils/super_admin_tabs.dart';

/// The selected Super Admin sidebar tab (see [SuperAdminTabs]). Same pattern
/// as the dispatcher's DashboardNavigationViewModel: it lives in a provider
/// so any view (e.g. All Reports -> "show on map") can switch tabs.
class SuperAdminNavigationViewModel extends Notifier<int> {
  @override
  int build() {
    // Reset to Overview whenever the signed-in admin changes (sign-out/in).
    ref.watch(authProvider.select((s) => s.admin?.uid));

    return SuperAdminTabs.overview;
  }

  void select(int index) {
    if (index == state) return;

    // A tab the account has no privilege for is never selected, whoever
    // asked (a button, a banner, "show on map").
    if (!ref.read(adminAccessProvider).canOpenTab(index)) return;

    state = index;
  }
}
