import 'dart:async';

import 'package:firebase_database/firebase_database.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../models/message_model.dart';

/// Manages Firebase Realtime Database subscriptions for chat messages.
///
/// One set of listeners per room. Handles:
/// - onChildAdded (new messages)
/// - onChildChanged (seen status changes)
/// - onChildRemoved (message deletion)
/// - Automatic cleanup on dispose
class ChatService {
  ChatService(this._rtdb);

  final FirebaseDatabase _rtdb;

  static const _tag = 'ChatService';

  StreamSubscription? _onAddedSub;
  StreamSubscription? _onChangedSub;
  StreamSubscription? _onRemovedSub;
  String? _subscribedRoomId;

  /// Subscribe to realtime messages for [roomId].
  void subscribe({
    required String roomId,
    required void Function(MessageModel message) onInsert,
    required void Function(MessageModel message) onUpdate,
    required void Function(String messageId) onDelete,
  }) {
    // Prevent duplicate subscriptions.
    if (_subscribedRoomId == roomId && _onAddedSub != null) {
      Log.d(_tag, 'Already subscribed to $roomId');
      return;
    }

    // Unsubscribe from previous room.
    unsubscribe();

    Log.i(_tag, 'Subscribing to room $roomId');

    _subscribedRoomId = roomId;

    final ref = _rtdb.ref('${AppConstants.rtdbMessages}/$roomId');

    _onAddedSub = ref.onChildAdded.listen((event) {
      try {
        final data = Map<String, dynamic>.from(event.snapshot.value as Map);
        data['id'] = event.snapshot.key;
        data['room_id'] = roomId;
        final msg = MessageModel.fromJson(data);
        Log.d(_tag, 'Realtime INSERT: ${msg.id}');
        onInsert(msg);
      } catch (e, stack) {
        Log.e(_tag, 'Failed to parse INSERT payload for room $roomId. Raw data: ${event.snapshot.value}', e, stack);
      }
    });

    _onChangedSub = ref.onChildChanged.listen((event) {
      try {
        final data = Map<String, dynamic>.from(event.snapshot.value as Map);
        data['id'] = event.snapshot.key;
        data['room_id'] = roomId;
        final msg = MessageModel.fromJson(data);
        Log.d(_tag, 'Realtime UPDATE: ${msg.id} seen=${msg.isSeen}');
        onUpdate(msg);
      } catch (e, stack) {
        Log.e(_tag, 'Failed to parse UPDATE payload for room $roomId. Raw data: ${event.snapshot.value}', e, stack);
      }
    });

    _onRemovedSub = ref.onChildRemoved.listen((event) {
      try {
        final id = event.snapshot.key;
        if (id != null) {
          Log.d(_tag, 'Realtime DELETE: $id');
          onDelete(id);
        }
      } catch (e, stack) {
        Log.e(_tag, 'Failed to parse DELETE payload', e, stack);
      }
    });
  }

  /// Unsubscribe from the current room.
  void unsubscribe() {
    if (_onAddedSub != null || _onChangedSub != null || _onRemovedSub != null) {
      Log.i(_tag, 'Unsubscribing from $_subscribedRoomId');
      _onAddedSub?.cancel();
      _onChangedSub?.cancel();
      _onRemovedSub?.cancel();
      _onAddedSub = null;
      _onChangedSub = null;
      _onRemovedSub = null;
      _subscribedRoomId = null;
    }
  }

  /// Whether currently subscribed to a room.
  bool get isSubscribed => _onAddedSub != null;

  /// The room currently subscribed to.
  String? get subscribedRoomId => _subscribedRoomId;
}
