import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/viewmodels/admin/super_admin_navigation_viewmodel.dart';

final superAdminNavigationProvider =
    NotifierProvider<SuperAdminNavigationViewModel, int>(
  SuperAdminNavigationViewModel.new,
);
