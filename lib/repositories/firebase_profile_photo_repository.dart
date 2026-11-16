import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '/repositories/profile_photo_repository.dart';

/// Avatar file:   Storage  `profile_pictures/{dispatcherId}.png`
/// Avatar link:   Firestore `dispatcher/{dispatcherId}.photoURL`
class FirebaseProfilePhotoRepository implements ProfilePhotoRepository {
  FirebaseProfilePhotoRepository({
    FirebaseStorage? storage,
    FirebaseFirestore? firestore,
  })  : _storage = storage ?? FirebaseStorage.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseStorage _storage;
  final FirebaseFirestore _firestore;

  @override
  Future<String> uploadProfilePhoto({
    required String dispatcherId,
    required Uint8List pngBytes,
  }) async {
    final ref = _storage.ref('profile_pictures/$dispatcherId.png');

    debugPrint('[profile photo] 1/3 uploading to ${ref.fullPath} '
        'in bucket ${_storage.bucket}');
    await ref.putData(
      pngBytes,
      SettableMetadata(contentType: 'image/png'),
    );

    debugPrint('[profile photo] 2/3 upload finished, getting download URL');
    final downloadUrl = await ref.getDownloadURL();

    // Every upload overwrites the same file, and Storage keeps the same
    // download token for it, so the URL itself never changes. A changing
    // `v` parameter makes browsers (and Image.network) fetch the new image
    // instead of showing the cached old one.
    final url = Uri.parse(downloadUrl).replace(queryParameters: {
      ...Uri.parse(downloadUrl).queryParameters,
      'v': DateTime.now().millisecondsSinceEpoch.toString(),
    }).toString();

    // Partial update: only touches photoURL, never the rest of the profile.
    debugPrint('[profile photo] 3/3 saving photoURL on dispatcher/$dispatcherId');
    await _firestore
        .collection('dispatcher')
        .doc(dispatcherId)
        .update({'photoURL': url});

    return url;
  }
}