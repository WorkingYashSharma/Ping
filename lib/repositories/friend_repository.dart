import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ping/core/utils/logger.dart';
import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../models/friend_request_model.dart';
import '../models/user_model.dart';

class FriendRepository {
  FriendRepository(this._firestore);

  final FirebaseFirestore _firestore;

  /// Send a friend request to [receiverId].
  Future<void> sendFriendRequest({
    required String senderId,
    required String receiverId,
    String? senderName,
    String? senderUsername,
  }) async {
    // Check if already friends
    final friends = await isFriend(senderId, receiverId);
    if (friends) throw const ApiException('You are already friends.');

    // Check if a request is already pending
    final existing = await _firestore
        .collection(AppConstants.collectionFriendRequests)
        .where('sender_id', isEqualTo: senderId)
        .where('receiver_id', isEqualTo: receiverId)
        .where('status', isEqualTo: FriendRequestStatus.pending.value)
        .get();

    if (existing.docs.isNotEmpty) {
      throw const ApiException('A friend request is already pending.');
    }

    await _firestore.collection(AppConstants.collectionFriendRequests).add({
      'sender_id': senderId,
      'receiver_id': receiverId,
      'status': FriendRequestStatus.pending.value,
      'created_at': FieldValue.serverTimestamp(),
      'sender_name': senderName,
      'sender_username': senderUsername,
    });
  }

  /// Accept a friend request.
  Future<void> acceptFriendRequest(FriendRequestModel request) async {
    final batch = _firestore.batch();

    // 1. Update request status
    final requestRef = _firestore
        .collection(AppConstants.collectionFriendRequests)
        .doc(request.id);
    batch.update(requestRef, {'status': FriendRequestStatus.accepted.value});

    // 2. Add to friends collection
    final friendRef = _firestore
        .collection(AppConstants.collectionFriends)
        .doc();
    batch.set(friendRef, {
      'user_ids': [request.senderId, request.receiverId],
      'created_at': FieldValue.serverTimestamp(),
    });

    // 3. Update friend_ids on both user documents for easy querying
    final senderRef = _firestore
        .collection(AppConstants.collectionUsers)
        .doc(request.senderId);
    final receiverRef = _firestore
        .collection(AppConstants.collectionUsers)
        .doc(request.receiverId);

    batch.update(senderRef, {
      'friend_ids': FieldValue.arrayUnion([request.receiverId]),
    });
    batch.update(receiverRef, {
      'friend_ids': FieldValue.arrayUnion([request.senderId]),
    });

    // 4. Activate any existing pending room between these two users
    final participants = [request.senderId, request.receiverId]..sort();
    final roomQuery = await _firestore
        .collection(AppConstants.collectionRooms)
        .where('participant_ids', isEqualTo: participants)
        .where('status', isEqualTo: 'pending')
        .get();

    for (final doc in roomQuery.docs) {
      batch.update(doc.reference, {'status': 'active'});
    }

    await batch.commit();
  }

  /// Reject a friend request.
  Future<void> rejectFriendRequest(String requestId) async {
    await _firestore
        .collection(AppConstants.collectionFriendRequests)
        .doc(requestId)
        .update({'status': FriendRequestStatus.rejected.value});
  }

  /// Stream pending requests for a user.
  Stream<List<FriendRequestModel>> watchPendingRequests(String userId) {
    return _firestore
        .collection(AppConstants.collectionFriendRequests)
        .where('receiver_id', isEqualTo: userId)
        .where('status', isEqualTo: FriendRequestStatus.pending.value)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => FriendRequestModel.fromJson(doc.data(), doc.id))
              .toList();
        });
  }

  /// Stream IDs of users I have sent pending requests to.
  Stream<List<String>> watchSentPendingRequestIds(String userId) {
    return _firestore
        .collection(AppConstants.collectionFriendRequests)
        .where('sender_id', isEqualTo: userId)
        .where('status', isEqualTo: FriendRequestStatus.pending.value)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => doc.data()['receiver_id'] as String)
              .toList();
        });
  }

  /// Stream friends for a user.
  Stream<List<String>> watchFriendIds(String userId) {
    return _firestore
        .collection(AppConstants.collectionFriends)
        .where('user_ids', arrayContains: userId)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            final ids = List<String>.from(doc.data()['user_ids']);
            return ids.firstWhere((id) => id != userId);
          }).toList();
        });
  }

  /// Check if two users are friends.
  Future<bool> isFriend(String userId1, String userId2) async {
    final snapshot = await _firestore
        .collection(AppConstants.collectionFriends)
        .where('user_ids', arrayContains: userId1)
        .get();

    return snapshot.docs.any((doc) {
      final ids = List<String>.from(doc.data()['user_ids']);
      return ids.contains(userId2);
    });
  }

  /// Fetch friend user objects.
  Future<List<UserModel>> getFriends(String userId) async {
    final snapshot = await _firestore
        .collection(AppConstants.collectionFriends)
        .where('user_ids', arrayContains: userId)
        .get();

    final friendIds = snapshot.docs.map((doc) {
      final ids = List<String>.from(doc.data()['user_ids']);
      return ids.firstWhere((id) => id != userId);
    }).toList();

    if (friendIds.isEmpty) return [];

    final userSnapshots = await _firestore
        .collection(AppConstants.collectionUsers)
        .where(FieldPath.documentId, whereIn: friendIds)
        .get();

    return userSnapshots.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return UserModel.fromJson(data);
    }).toList();
  }

  /// Stream of user objects for all friends.
  Stream<List<UserModel>> watchFriends(String userId) {
    return _firestore
        .collection(AppConstants.collectionFriends)
        .where('user_ids', arrayContains: userId)
        .snapshots()
        .asyncMap((snapshot) async {
          final friendIds = snapshot.docs.map((doc) {
            final ids = List<String>.from(doc.data()['user_ids']);
            return ids.firstWhere((id) => id != userId);
          }).toList();

          if (friendIds.isEmpty) return [];

          // Fetch user objects for these IDs
          final userSnapshots = await _firestore
              .collection(AppConstants.collectionUsers)
              .where(FieldPath.documentId, whereIn: friendIds)
              .get();

          return userSnapshots.docs.map((doc) {
            final data = Map<String, dynamic>.from(doc.data());
            data['id'] = doc.id;
            return UserModel.fromJson(data);
          }).toList();
        });
  }

  /// Remove a friend.
  Future<void> removeFriend(String userId1, String userId2) async {
    try {
      final batch = _firestore.batch();

      // 1. Find and delete the friendship document
      final friendshipQuery = await _firestore
          .collection(AppConstants.collectionFriends)
          .where('user_ids', arrayContains: userId1)
          .get();

      final friendshipDoc = friendshipQuery.docs.firstWhere(
        (doc) => List<String>.from(doc.data()['user_ids']).contains(userId2),
      );
      batch.delete(friendshipDoc.reference);

      // 2. Update friend_ids on both user documents
      final user1Ref = _firestore
          .collection(AppConstants.collectionUsers)
          .doc(userId1);
      final user2Ref = _firestore
          .collection(AppConstants.collectionUsers)
          .doc(userId2);

      batch.update(user1Ref, {
        'friend_ids': FieldValue.arrayRemove([userId2]),
      });
      batch.update(user2Ref, {
        'friend_ids': FieldValue.arrayRemove([userId1]),
      });

      // 3. Find and delete the associated room
      final participants = [userId1, userId2]..sort();
      final roomQuery = await _firestore
          .collection(AppConstants.collectionRooms)
          .where('participant_ids', isEqualTo: participants)
          .get();

      for (final doc in roomQuery.docs) {
        batch.delete(doc.reference);
      }

      await batch.commit();
    } catch (e, stack) {
      Log.e('FriendRepository', 'removeFriend failed', e, stack);
      throw ApiException('Failed to remove friend. Please try again.', e);
    }
  }
}
