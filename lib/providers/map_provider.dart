import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/map_state.dart';
import '/viewmodels/map_viewmodel.dart';

final mapProvider =
    NotifierProvider<MapViewModel, MapState>(
  MapViewModel.new,
);