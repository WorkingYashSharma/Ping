import 'package:firebase_database/firebase_database.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../models/presence_model.dart';

/// Repository for presence read operations.
class PresenceRepository {
  PresenceRepository(this._rtdb);

  final FirebaseDatabase _rtdb;

  static const _tag = 'PresenceRepository';

  DatabaseReference _presenceRef(String userId) =>
      _rtdb.ref('${AppConstants.rtdbPresence}/$userId');

  /// Get presence for a specific user.
  Future<PresenceModel?> getPresence(String userId) async {
    try {
      final snapshot = await _presenceRef(userId).get();
      if (!snapshot.exists) return null;

      final data = Map<String, dynamic>.from(snapshot.value as Map);
      data['user_id'] = userId;
      return PresenceModel.fromJson(data);
    } catch (e, stack) {
      Log.e(_tag, 'getPresence failed', e, stack);
      return null;
    }
  }

  /// Get presence for the other user in a room.
  Future<PresenceModel?> getRoomPartnerPresence({
    required String roomId,
    required String currentUserId,
    required String otherUserId,
  }) async {
    try {
      return await getPresence(otherUserId);
    } catch (e, stack) {
      Log.e(_tag, 'getRoomPartnerPresence failed', e, stack);
      return null;
    }
  }

  /// Stream presence changes for a specific user (realtime).
  Stream<PresenceModel?> watchPresence(String userId) {
    return _presenceRef(userId).onValue.map((event) {
      if (!event.snapshot.exists) return null;
      final data = Map<String, dynamic>.from(event.snapshot.value as Map);
      data['user_id'] = userId;
      return PresenceModel.fromJson(data);
    });
  }
}
