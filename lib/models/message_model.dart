import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';

/// Represents a chat message.
@immutable
class MessageModel {
  const MessageModel({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.content,
    this.type = AppConstants.messageTypeText,
    this.isSeen = false,
    this.seenAt,
    this.isDelivered = false,
    this.deliveredAt,
    this.disappearSeconds,
    required this.createdAt,
    this.status = MessageStatus.sent,
    this.reactions = const {},
    this.replyToId,
    this.replyToContent,
    this.replyToSenderId,
    this.isEdited = false,
  });

  final String id;
  final String roomId;
  final String senderId;
  final String content;
  final String type;
  final bool isSeen;
  final DateTime? seenAt;
  final bool isDelivered;
  final DateTime? deliveredAt;
  final int? disappearSeconds;
  final DateTime createdAt;

  /// Client-side status for optimistic UI.
  final MessageStatus status;

  /// Map of userId -> emoji reaction
  final Map<String, String> reactions;

  /// Reply metadata
  final String? replyToId;
  final String? replyToContent;
  final String? replyToSenderId;

  /// Whether the message was edited
  final bool isEdited;

  /// Whether this message should be auto-deleted based on seen time.
  bool get isExpired {
    if (disappearSeconds == null || seenAt == null) return false;
    return DateTime.now().isAfter(
      seenAt!.add(Duration(seconds: disappearSeconds!)),
    );
  }

  /// Seconds remaining before disappearing. Null if not applicable.
  int? get secondsRemaining {
    if (disappearSeconds == null || seenAt == null) return null;
    final expiresAt = seenAt!.add(Duration(seconds: disappearSeconds!));
    final remaining = expiresAt.difference(DateTime.now()).inSeconds;
    return remaining > 0 ? remaining : 0;
  }

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      id: json['id'] as String? ?? '',
      roomId: json['room_id'] as String? ?? '',
      senderId: json['sender_id'] as String? ?? '',
      content: json['content'] as String? ?? '',
      type: json['type'] as String? ?? AppConstants.messageTypeText,
      isSeen: json['is_seen'] as bool? ?? false,
      seenAt: _parseDateTime(json['seen_at']),
      isDelivered: json['is_delivered'] as bool? ?? false,
      deliveredAt: _parseDateTime(json['delivered_at']),
      disappearSeconds: json['disappear_seconds'] as int?,
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
      status: json['status'] != null
          ? MessageStatus.values.byName(json['status'] as String)
          : MessageStatus.sent,
      reactions: json['reactions'] != null
          ? Map<String, String>.from(json['reactions'] as Map)
          : const {},
      replyToId: json['reply_to_id'] as String?,
      replyToContent: json['reply_to_content'] as String?,
      replyToSenderId: json['reply_to_sender_id'] as String?,
      isEdited: json['is_edited'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'room_id': roomId,
        'sender_id': senderId,
        'content': content,
        'type': type,
        'disappear_seconds': disappearSeconds,
        'created_at': createdAt.millisecondsSinceEpoch,
        'status': status.name,
        'is_seen': isSeen,
        'seen_at': seenAt?.millisecondsSinceEpoch,
        'is_delivered': isDelivered,
        'delivered_at': deliveredAt?.millisecondsSinceEpoch,
        'reactions': reactions,
        'reply_to_id': replyToId,
        'reply_to_content': replyToContent,
        'reply_to_sender_id': replyToSenderId,
        'is_edited': isEdited,
      };

  MessageModel copyWith({
    bool? isSeen,
    DateTime? seenAt,
    bool? isDelivered,
    DateTime? deliveredAt,
    MessageStatus? status,
    Map<String, String>? reactions,
    String? content,
    bool? isEdited,
  }) {
    return MessageModel(
      id: id,
      roomId: roomId,
      senderId: senderId,
      content: content ?? this.content,
      type: type,
      isSeen: isSeen ?? this.isSeen,
      seenAt: seenAt ?? this.seenAt,
      isDelivered: isDelivered ?? this.isDelivered,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      disappearSeconds: disappearSeconds,
      createdAt: createdAt,
      status: status ?? this.status,
      reactions: reactions ?? this.reactions,
      replyToId: replyToId,
      replyToContent: replyToContent,
      replyToSenderId: replyToSenderId,
      isEdited: isEdited ?? this.isEdited,
    );
  }

  /// Parse a DateTime from various formats (RTDB timestamp, ISO string, etc.)
  static DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MessageModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'MessageModel(id: $id, status: $status)';
}

/// Client-side message status for optimistic UI.
enum MessageStatus {
  /// Queued locally, not yet sent to server.
  pending,

  /// Successfully inserted into Firebase.
  sent,

  /// Failed to send — eligible for retry.
  failed,
}
