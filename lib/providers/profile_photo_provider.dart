import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/repositories/firebase_profile_photo_repository.dart';
import '/repositories/profile_photo_repository.dart';
import '/state/profile_photo_state.dart';
import '/viewmodels/profile_photo_viewmodel.dart';

final profilePhotoRepositoryProvider = Provider<ProfilePhotoRepository>((ref) {
  return FirebaseProfilePhotoRepository();
});

final profilePhotoProvider =
    NotifierProvider<ProfilePhotoViewModel, ProfilePhotoState>(
  ProfilePhotoViewModel.new,
);