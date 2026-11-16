class ProfilePhotoState {
  final bool isUploading;
  final String? errorMessage;

  const ProfilePhotoState({this.isUploading = false, this.errorMessage});

  ProfilePhotoState copyWith({bool? isUploading, String? errorMessage}) {
    return ProfilePhotoState(
      isUploading: isUploading ?? this.isUploading,
      // Not `??`: passing null clears the error.
      errorMessage: errorMessage,
    );
  }
}