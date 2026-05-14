import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/utils/logger.dart';

final firebaseStorageProvider = Provider<FirebaseStorage>((ref) {
  return FirebaseStorage.instance;
});

final storageRepositoryProvider = Provider<StorageRepository>((ref) {
  return StorageRepository(ref.watch(firebaseStorageProvider));
});

class StorageRepository {
  StorageRepository(this._storage);

  final FirebaseStorage _storage;
  static const _tag = 'StorageRepository';

  /// Upload a file to Firebase Storage and return the download URL.
  Future<String> uploadAvatar({
    required String userId,
    required File file,
  }) async {
    try {
      final ref = _storage.ref().child('avatars').child('$userId.jpg');
      final uploadTask = ref.putFile(file);
      final snapshot = await uploadTask;
      final url = await snapshot.ref.getDownloadURL();
      Log.i(_tag, 'Avatar uploaded for $userId: $url');
      return url;
    } catch (e, stack) {
      Log.e(_tag, 'uploadAvatar failed', e, stack);
      throw Exception('Failed to upload image. Please try again.');
    }
  }
}
