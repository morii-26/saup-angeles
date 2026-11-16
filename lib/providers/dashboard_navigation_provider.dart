import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/viewmodels/dashboard_navigation_viewmodel.dart';

final dashboardNavigationProvider =
    NotifierProvider<DashboardNavigationViewModel, int>(
  DashboardNavigationViewModel.new,
);