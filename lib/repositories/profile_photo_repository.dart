import 'dart:typed_data';

abstract class ProfilePhotoRepository {
  /// Stores [pngBytes] as the dispatcher's avatar, saves the resulting
  /// download URL on their Firestore profile (`photoURL`), and returns it.
  Future<String> uploadProfilePhoto({
    required String dispatcherId,
    required Uint8List pngBytes,
  });
}