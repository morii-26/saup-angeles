import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/providers/profile_photo_provider.dart';
import '/state/profile_photo_state.dart';
import '/utils/avatar_image.dart';

/// Largest file we'll even try to decode.
const int kMaxAvatarUploadBytes = 5 * 1024 * 1024;

/// Firebase Storage retries failed uploads for up to 10 minutes, which looks
/// like an endless spinner. Give up sooner and say so.
const Duration kAvatarUploadTimeout = Duration(seconds: 30);

class ProfilePhotoViewModel extends Notifier<ProfilePhotoState> {
  @override
  ProfilePhotoState build() {
    // A different dispatcher signing in starts from a clean slate.
    ref.watch(currentDispatcherProvider.select((d) => d?.uid));
    return const ProfilePhotoState();
  }

  /// Resizes [rawBytes] to a PNG, uploads it, saves the URL on the
  /// dispatcher's profile, and updates the signed-in user so every avatar in
  /// the app refreshes. Returns `true` on success; on failure
  /// [ProfilePhotoState.errorMessage] says why.
  Future<bool> uploadPhoto(Uint8List rawBytes) async {
    if (state.isUploading) return false;

    final dispatcherId = ref.read(currentDispatcherProvider)?.uid;
    if (dispatcherId == null) return false;

    if (rawBytes.length > kMaxAvatarUploadBytes) {
      state = const ProfilePhotoState(
        errorMessage: 'That image is too large. Please choose one under 5 MB.',
      );
      return false;
    }

    state = const ProfilePhotoState(isUploading: true);

    try {
      final png = await toAvatarPng(rawBytes);
      debugPrint('[profile photo] resized to ${png.length} bytes, uploading...');

      final url = await ref
          .read(profilePhotoRepositoryProvider)
          .uploadProfilePhoto(dispatcherId: dispatcherId, pngBytes: png)
          .timeout(kAvatarUploadTimeout);
      debugPrint('[profile photo] upload and Firestore update done');

      // Skip if the dispatcher signed out while the upload was running.
      if (ref.read(currentDispatcherProvider)?.uid == dispatcherId) {
        ref.read(authProvider.notifier).updatePhotoUrl(url);
      }

      state = const ProfilePhotoState();
      return true;
    } on FormatException {
      state = const ProfilePhotoState(
        errorMessage: 'That file could not be read as an image.',
      );
      return false;
    } on TimeoutException {
      debugPrint('[profile photo] timed out after $kAvatarUploadTimeout');
      state = const ProfilePhotoState(
        errorMessage: 'The upload timed out. Check that Cloud Storage is '
            'enabled for this project and that its rules are published.',
      );
      return false;
    } on FirebaseException catch (e) {
      debugPrint('[profile photo] Firebase error ${e.code}: ${e.message}');
      state = ProfilePhotoState(
        errorMessage: 'Upload failed (${e.code}). Check your Storage and '
            'Firestore rules.',
      );
      return false;
    } catch (e) {
      debugPrint('Profile photo upload failed: $e');
      state = const ProfilePhotoState(
        errorMessage: 'Upload failed. Check your connection and try again.',
      );
      return false;
    }
  }
}