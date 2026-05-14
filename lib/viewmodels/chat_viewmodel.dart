import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';


import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/message_model.dart';
import '../repositories/message_repository.dart';
import '../services/chat_service.dart';
import '../services/offline_sync_service.dart';
import '../services/firebase_service.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── Providers ──

final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService(ref.watch(realtimeDbProvider));
});

/// Provide a ChatViewModel scoped to a specific room.
final chatViewModelProvider =
    StateNotifierProvider.family.autoDispose<ChatViewModel, ChatState, String>(
  (ref, roomId) {
    final currentUserId =
        ref.watch(authViewModelProvider).currentUser?.id ?? '';
    return ChatViewModel(
      roomId: roomId,
      currentUserId: currentUserId,
      messageRepo: ref.watch(messageRepositoryProvider),
      chatService: ref.watch(chatServiceProvider),
      offlineSyncService: ref.watch(offlineSyncServiceProvider),
    );
  },
);

// ── State ──

@immutable
class ChatState {
  const ChatState({
    this.messages = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
    this.failedMessageIds = const {},
    this.localDeletedIds = const {},
    this.replyingTo,
    this.editingMessage,
  });

  final List<MessageModel> messages;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final String? error;

  /// IDs of messages that failed to send (for retry UI).
  final Set<String> failedMessageIds;
  final Set<String> localDeletedIds;

  final MessageModel? replyingTo;
  final MessageModel? editingMessage;

  ChatState copyWith({
    List<MessageModel>? messages,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    String? error,
    Set<String>? failedMessageIds,
    Set<String>? localDeletedIds,
    MessageModel? replyingTo,
    MessageModel? editingMessage,
    bool clearError = false,
    bool clearReply = false,
    bool clearEdit = false,
  }) {
    return ChatState(
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
      failedMessageIds: failedMessageIds ?? this.failedMessageIds,
      localDeletedIds: localDeletedIds ?? this.localDeletedIds,
      replyingTo: clearReply ? null : (replyingTo ?? this.replyingTo),
      editingMessage: clearEdit ? null : (editingMessage ?? this.editingMessage),
    );
  }
}

// ── ViewModel ──

class ChatViewModel extends StateNotifier<ChatState> {
  ChatViewModel({
    required this.roomId,
    required this.currentUserId,
    required MessageRepository messageRepo,
    required ChatService chatService,
    required OfflineSyncService offlineSyncService,
  })  : _messageRepo = messageRepo,
        _chatService = chatService,
        _offlineSyncService = offlineSyncService,
        super(const ChatState()) {
    _init();
  }

  final String roomId;
  final String currentUserId;
  final MessageRepository _messageRepo;
  final ChatService _chatService;
  final OfflineSyncService _offlineSyncService;

  static const _tag = 'ChatViewModel';


  /// Set of message IDs we've already seen (prevents duplicates from realtime).
  final Set<String> _knownIds = {};

  void _init() {
    _loadInitialMessages();
    _subscribeRealtime();
    _messageRepo.markAllDelivered(roomId: roomId, currentUserId: currentUserId);
    _messageRepo.markAllSeen(roomId: roomId, currentUserId: currentUserId);
    
    _offlineSyncService.startAutoSync((confirmedMsg) {
      if (mounted) {
        state = state.copyWith(
          messages: state.messages.map((m) {
            return m.id == confirmedMsg.id 
                ? confirmedMsg.copyWith(status: MessageStatus.sent) 
                : m;
          }).toList(),
          failedMessageIds: state.failedMessageIds
              .where((id) => id != confirmedMsg.id)
              .toSet(),
        );
      }
    });
  }

  // ── Load Messages ──

  Future<void> _loadInitialMessages() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final messages = await _messageRepo.getMessages(roomId: roomId);
      for (final m in messages) {
        _knownIds.add(m.id);
      }
      
      final pendingMessages = await _offlineSyncService.getPendingMessages(roomId);
      
      Log.d(_tag, 'Loaded ${messages.length} messages from DB + ${pendingMessages.length} pending');

      if (mounted) {
        _applyMessagesUpdate([...messages, ...pendingMessages]);
        state = state.copyWith(
          isLoading: false,
          hasMore: messages.length >= AppConstants.messagesPageSize,
          failedMessageIds: {
            ...state.failedMessageIds,
            ...pendingMessages.map((m) => m.id),
          },
        );
        Log.d(_tag, 'Initial load merged. Total messages in state: ${state.messages.length}');
      }

      _messageRepo.markAllSeen(
        roomId: roomId,
        currentUserId: currentUserId,
      );
    } on AppException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      Log.e(_tag, 'loadInitial failed', e);
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load messages.',
      );
    }
  }

  /// Load older messages (pagination).
  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore || state.messages.isEmpty) return;

    state = state.copyWith(isLoadingMore: true);

    try {
      final oldest = state.messages.last;
      final older = await _messageRepo.getMessages(
        roomId: roomId,
        before: oldest.createdAt,
      );

      _applyMessagesUpdate(older);
      state = state.copyWith(
        isLoadingMore: false,
        hasMore: older.length >= AppConstants.messagesPageSize,
      );
    } catch (e) {
      Log.e(_tag, 'loadMore failed', e);
      state = state.copyWith(isLoadingMore: false);
    }
  }

  // ── Send Message ──

  void setReplyingTo(MessageModel? message) {
    state = state.copyWith(replyingTo: message, clearReply: message == null);
  }

  void setEditingMessage(MessageModel? message) {
    state = state.copyWith(editingMessage: message, clearEdit: message == null);
  }

  Future<void> sendMessage(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;

    final replyingTo = state.replyingTo;

    final optimistic = MessageModel(
      id: _messageRepo.generateMessageId(roomId),
      roomId: roomId,
      senderId: currentUserId,
      content: trimmed,
      createdAt: DateTime.now(),
      status: MessageStatus.pending,
      replyToId: replyingTo?.id,
      replyToContent: replyingTo?.content,
      replyToSenderId: replyingTo?.senderId,
    );

    _knownIds.add(optimistic.id);

    // Clear reply state immediately after sending
    state = state.copyWith(
      messages: [optimistic, ...state.messages],
      clearReply: true,
    );

    await _offlineSyncService.savePendingMessage(optimistic);

    try {
      final confirmed = await _messageRepo.sendMessage(optimistic);

      await _offlineSyncService.removePendingMessage(optimistic.id);

      // Add the confirmed message ID to known IDs to deduplicate realtime.
      _knownIds.add(confirmed.id);

      state = state.copyWith(
        messages: state.messages.map((m) {
          return m.id == optimistic.id
              ? confirmed.copyWith(status: MessageStatus.sent)
              : m;
        }).toList(),
      );
    } catch (e) {
      Log.e(_tag, 'sendMessage failed', e);

      state = state.copyWith(
        messages: state.messages.map((m) {
          return m.id == optimistic.id
              ? m.copyWith(status: MessageStatus.failed)
              : m;
        }).toList(),
        failedMessageIds: {...state.failedMessageIds, optimistic.id},
      );
    }
  }

  Future<void> editMessage(String messageId, String newContent) async {
    final trimmed = newContent.trim();
    if (trimmed.isEmpty) return;

    final original = state.messages.firstWhere((m) => m.id == messageId);
    if (original.content == trimmed) {
      setEditingMessage(null);
      return;
    }

    // Optimistic update
    state = state.copyWith(
      messages: state.messages.map((m) {
        return m.id == messageId ? m.copyWith(content: trimmed, isEdited: true) : m;
      }).toList(),
      clearEdit: true,
    );

    try {
      await _messageRepo.editMessage(
        roomId: roomId,
        messageId: messageId,
        newContent: trimmed,
      );
    } catch (e) {
      Log.e(_tag, 'editMessage failed', e);
      // Revert optimistic update
      state = state.copyWith(
        messages: state.messages.map((m) {
          return m.id == messageId ? original : m;
        }).toList(),
      );
    }
  }

  Future<void> deleteMessage(String messageId, {bool forEveryone = false}) async {
    // Optimistic delete
    final originalMessages = state.messages;
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != messageId).toList(),
    );

    try {
      if (forEveryone) {
        await _messageRepo.deleteMessage(roomId: roomId, messageId: messageId);
      } else {
        // Just keep it out of state. In a real app, we'd persist this local deletion.
        // For now, removing it from 'messages' and adding to localDeletedIds is enough.
        state = state.copyWith(
          localDeletedIds: {...state.localDeletedIds, messageId},
        );
      }
    } catch (e) {
      Log.e(_tag, 'deleteMessage failed', e);
      // Revert
      state = state.copyWith(messages: originalMessages);
    }
  }

  /// Retry a failed message.
  Future<void> retryMessage(String messageId) async {
    final msg = state.messages.firstWhere(
      (m) => m.id == messageId,
      orElse: () => throw const NotFoundException('Message not found'),
    );

    state = state.copyWith(
      messages: state.messages.map((m) {
        return m.id == messageId
            ? m.copyWith(status: MessageStatus.pending)
            : m;
      }).toList(),
      failedMessageIds: state.failedMessageIds
          .where((id) => id != messageId)
          .toSet(),
    );

    try {
      final confirmed = await _messageRepo.sendMessage(msg);
      await _offlineSyncService.removePendingMessage(msg.id);
      
      state = state.copyWith(
        messages: state.messages.map((m) {
          return m.id == messageId
              ? confirmed.copyWith(status: MessageStatus.sent)
              : m;
        }).toList(),
      );
    } catch (e) {
      state = state.copyWith(
        messages: state.messages.map((m) {
          return m.id == messageId
              ? m.copyWith(status: MessageStatus.failed)
              : m;
        }).toList(),
        failedMessageIds: {...state.failedMessageIds, messageId},
      );
    }
  }

  /// Mark a specific message as seen.
  void markSeen(String messageId) {
    final msg = state.messages.firstWhere(
      (m) => m.id == messageId,
      orElse: () => throw const NotFoundException('Message not found'),
    );
    if (msg.isSeen) return;
    
    state = state.copyWith(
      messages: state.messages.map((m) {
        return m.id == messageId ? m.copyWith(isSeen: true) : m;
      }).toList(),
    );

    _messageRepo.markSeen(roomId, messageId);
  }

  // ── Realtime ──

  void _subscribeRealtime() {
    _chatService.subscribe(
      roomId: roomId,
      onInsert: _handleRealtimeInsert,
      onUpdate: _handleRealtimeUpdate,
      onDelete: _handleRealtimeDelete,
    );
  }

  /// Toggle a reaction on a message.
  Future<void> toggleReaction(String messageId, String emoji) async {
    await _messageRepo.toggleReaction(
      roomId: roomId,
      messageId: messageId,
      userId: currentUserId,
      emoji: emoji,
    );
  }

  /// Clear all pending messages for this room.
  Future<void> clearOfflineQueue() async {
    await _offlineSyncService.clearQueue(roomId);
  }

  void _handleRealtimeInsert(MessageModel message) {
    if (_knownIds.contains(message.id)) return;

    _knownIds.add(message.id);

    // If we're in the chat and receive a message from the other user, mark it as seen & delivered.
    if (message.senderId != currentUserId && !message.isSeen) {
      _messageRepo.markSeen(roomId, message.id);
    }
 
    _applyMessagesUpdate([message]);
    Log.d(_tag, 'Message added to state: ${message.id}. Total: ${state.messages.length}');
  }
 
  void _handleRealtimeUpdate(MessageModel updated) {
    _applyMessagesUpdate([updated]);
  }
 
  /// Centralized helper to update message list with deduplication and sorting.
  void _applyMessagesUpdate(List<MessageModel> newMessages) {
    final Map<String, MessageModel> merged = {
      for (var m in state.messages) if (!state.localDeletedIds.contains(m.id)) m.id: m,
      for (var m in newMessages) if (!state.localDeletedIds.contains(m.id)) m.id: m,
    };
 
    final sorted = merged.values.toList()
      ..sort((a, b) {
        // Primary sort: createdAt descending
        final cmp = b.createdAt.compareTo(a.createdAt);
        if (cmp != 0) return cmp;
        // Secondary sort: ID descending (fallback for same millisecond)
        return b.id.compareTo(a.id);
      });
 
    state = state.copyWith(messages: sorted);
  }

  void _handleRealtimeDelete(String deletedId) {
    Log.w(_tag, 'Realtime DELETE received for: $deletedId');
    _knownIds.remove(deletedId);
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != deletedId).toList(),
    );
  }

  // ── Cleanup ──

  @override
  void dispose() {
    _chatService.unsubscribe();
    super.dispose();
  }
}
