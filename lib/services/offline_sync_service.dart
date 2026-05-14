import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';
import '../models/message_model.dart';
import '../repositories/message_repository.dart';

final offlineSyncServiceProvider = Provider<OfflineSyncService>((ref) {
  return OfflineSyncService(ref.watch(messageRepositoryProvider));
});

/// Manages the offline message queue and auto-retry mechanism.
class OfflineSyncService {
  OfflineSyncService(this._messageRepo);

  final MessageRepository _messageRepo;
  static const _tag = 'OfflineSyncService';
  static const _prefsKey = 'ping_offline_messages';

  /// Save a pending message to local storage.
  Future<void> savePendingMessage(MessageModel message) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = prefs.getStringList(_prefsKey) ?? [];
      
      // Prevent duplicates by checking ID
      final existing = currentList.map((e) => MessageModel.fromJson(jsonDecode(e))).toList();
      if (existing.any((m) => m.id == message.id)) return;

      currentList.add(jsonEncode(message.toJson()));
      await prefs.setStringList(_prefsKey, currentList);
      Log.i(_tag, 'Saved pending message to queue: ${message.id}');
    } catch (e, stack) {
      Log.e(_tag, 'Failed to save pending message', e, stack);
    }
  }

  /// Remove a message from local storage (called after successful send).
  Future<void> removePendingMessage(String messageId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = prefs.getStringList(_prefsKey) ?? [];
      
      final updatedList = currentList.where((str) {
        final decoded = jsonDecode(str) as Map<String, dynamic>;
        return decoded['id'] != messageId;
      }).toList();

      await prefs.setStringList(_prefsKey, updatedList);
      Log.i(_tag, 'Removed message from queue: $messageId');
    } catch (e, stack) {
      Log.e(_tag, 'Failed to remove pending message', e, stack);
    }
  }

  /// Clear all pending messages for a specific room.
  Future<void> clearQueue(String roomId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = prefs.getStringList(_prefsKey) ?? [];
      
      final updatedList = currentList.where((str) {
        final decoded = jsonDecode(str) as Map<String, dynamic>;
        return decoded['room_id'] != roomId;
      }).toList();

      await prefs.setStringList(_prefsKey, updatedList);
      Log.i(_tag, 'Cleared offline queue for room: $roomId');
    } catch (e, stack) {
      Log.e(_tag, 'Failed to clear queue', e, stack);
    }
  }

  /// Get all pending messages, sorted by creation time.
  Future<List<MessageModel>> getPendingMessages(String roomId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = prefs.getStringList(_prefsKey) ?? [];
      
      final messages = currentList.map((str) {
        return MessageModel.fromJson(jsonDecode(str));
      }).where((m) => m.roomId == roomId).toList();

      // Sort oldest first to preserve order on retry
      messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return messages;
    } catch (e, stack) {
      Log.e(_tag, 'Failed to get pending messages', e, stack);
      return [];
    }
  }

  /// Listen to connectivity changes and auto-retry all pending messages.
  void startAutoSync(void Function(MessageModel) onSyncSuccess) {
    Connectivity().onConnectivityChanged.listen((result) async {
      // result is a List<ConnectivityResult> in connectivity_plus 6.x
      if (result.contains(ConnectivityResult.none)) return;
      
      Log.i(_tag, 'Network restored. Attempting auto-sync...');
      
      try {
        final prefs = await SharedPreferences.getInstance();
        final currentList = prefs.getStringList(_prefsKey) ?? [];
        if (currentList.isEmpty) return;

        final messages = currentList.map((str) => MessageModel.fromJson(jsonDecode(str))).toList();
        messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

        for (final msg in messages) {
          try {
            final confirmed = await _messageRepo.sendMessage(msg);
            await removePendingMessage(msg.id);
            onSyncSuccess(confirmed);
          } on FirebaseException catch (e) {
            Log.e(_tag, 'Auto-sync failed for message: ${msg.id} with FirebaseException: ${e.code}', e);
            
            // If the room is not found or permission is denied, it's an unrecoverable error.
            // Remove the message from the queue so it doesn't get stuck forever.
            if (e.code == 'not-found' || e.code == 'permission-denied') {
              Log.w(_tag, 'Discarding poison-pill message ${msg.id} due to unrecoverable error: ${e.code}');
              await removePendingMessage(msg.id);
            } else {
              // For other errors (e.g. network timeout), stop processing this batch and try later.
              break;
            }
          } catch (e) {
            Log.e(_tag, 'Auto-sync failed for message: ${msg.id}', e);
            // Stop syncing this batch if we hit a general error
            break;
          }
        }
      } catch (e) {
        Log.e(_tag, 'Auto-sync process failed', e);
      }
    });
  }
}
