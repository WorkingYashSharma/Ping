import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

enum RoomStatus { pending, active, ended }

/// Represents a 1:1 chat room.
///
/// [otherUser] is populated by joins at the repository level —
/// it's the other participant (not the current user).
@immutable
class RoomModel {
  const RoomModel({
    required this.id,
    required this.createdAt,
    this.status = RoomStatus.active,
    this.senderId,
    this.otherUserId,
    this.otherUsername,
    this.otherDisplayName,
    this.otherAvatarUrl,
    this.lastMessageContent,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.isAnonymous = false,
    this.anonymousName,
    this.anonymousAvatar,
    this.endedBy,
    this.revealRequests = const {},
    this.isSaveChatAllowed = false,
    this.isScreenshotAllowed = false,
    this.saveChatRequests = const {},
    this.screenshotRequests = const {},
    this.secretHints = const {},
    this.vibe = const {},
    this.isFlash = false,
    this.flashExpiresAt,
    this.flashVerdict = const {},
    this.flashMood,
    this.isFlare = false,
  });

  final String id;
  final DateTime createdAt;
  final RoomStatus status;
  final String? senderId;

  // ── Joined fields (from users collection) ──
  final String? otherUserId;
  final String? otherUsername;
  final String? otherDisplayName;
  final String? otherAvatarUrl;

  // ── Anonymous fields ──
  final bool isAnonymous;
  final String? anonymousName;
  final String? anonymousAvatar;
  final String? endedBy;
  final Map<String, bool> revealRequests;
  final bool isSaveChatAllowed;
  final bool isScreenshotAllowed;
  final Map<String, String> saveChatRequests;
  final Map<String, String> screenshotRequests;
  final Map<String, dynamic> secretHints;
  final Map<String, dynamic> vibe;

  // ── Flash Vibe fields ──
  final bool isFlash;
  final DateTime? flashExpiresAt;
  final Map<String, String> flashVerdict; // userId -> 'keep' | 'burn'
  final String? flashMood;
  final bool isFlare;

  // ── Derived / aggregated ──
  final String? lastMessageContent;
  final DateTime? lastMessageAt;
  final int unreadCount;

  bool get isPending => status == RoomStatus.pending;
  bool get isActive => status == RoomStatus.active;
  bool get isEnded => status == RoomStatus.ended;

  /// Check if a specific user has requested to reveal their identity.
  bool hasRequestedReveal(String userId) => revealRequests[userId] == true;

  /// Check if a specific user has explicitly declined to reveal their identity.
  bool hasDeclinedReveal(String userId) => revealRequests[userId] == false;

  bool hasPendingSaveChatRequestFrom(String partnerId) => saveChatRequests[partnerId] == 'pending';
  bool hasPendingScreenshotRequestFrom(String partnerId) => screenshotRequests[partnerId] == 'pending';

  // ── Secret Hints ──
  bool hasPendingSecretHintRequestFrom(String partnerId) => secretHints[partnerId]?['status'] == 'requested';
  bool hasApprovedSecretHintFor(String myId) => secretHints[myId]?['status'] == 'approved';
  bool hasSecretQuestionFrom(String partnerId) => secretHints[partnerId]?['status'] == 'asked';
  bool hasSecretAnswerFor(String myId) => secretHints[myId]?['status'] == 'answered';
  bool hasDeclinedSecretHintFor(String myId) => secretHints[myId]?['status'] == 'declined';
  String? getSecretQuestionFrom(String partnerId) => secretHints[partnerId]?['question'] as String?;
  String? getSecretAnswerFor(String myId) => secretHints[myId]?['answer'] as String?;

  // ── Vibe Check ──
  String? getVibeColor(String userId) => vibe[userId]?['color'] as String?;
  bool isPulsing(String userId) => vibe[userId]?['is_pulsing'] == true;
  bool get bothPulsing {
    if (vibe.length < 2) return false;
    return vibe.values.every((v) => v['is_pulsing'] == true);
  }

  // ── Flash Vibe helpers ──
  bool get isFlashExpired => flashExpiresAt != null && DateTime.now().isAfter(flashExpiresAt!);
  int get flashSecondsRemaining {
    if (flashExpiresAt == null) return 0;
    final diff = flashExpiresAt!.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }
  bool hasUserKept(String userId) => flashVerdict[userId] == 'keep';
  bool hasUserBurned(String userId) => flashVerdict[userId] == 'burn';
  bool get bothKept => flashVerdict.length >= 2 && flashVerdict.values.every((v) => v == 'keep');
  bool get anyBurned => flashVerdict.values.any((v) => v == 'burn');
  bool get isVerdictComplete => flashVerdict.length >= 2;

  /// Check if both users in a 1:1 chat have agreed to reveal.
  bool get canRevealIdentity {
    if (revealRequests.isEmpty) return false;
    // Both participants must have set their request to true
    return revealRequests.values.length == 2 && 
           revealRequests.values.every((v) => v == true);
  }

  /// Whether the room was previously anonymous but has revealed identities.
  bool get isExAnonymous => !isAnonymous && revealRequests.isNotEmpty;

  /// Display name for the room — the other participant's label.
  String get label {
    if (isAnonymous) return anonymousName ?? 'Anonymous';
    return (otherDisplayName != null && otherDisplayName!.isNotEmpty)
        ? otherDisplayName!
        : otherUsername ?? 'Unknown';
  }

  /// Create from Firestore document data.
  factory RoomModel.fromFirestore(Map<String, dynamic> data) {
    return RoomModel(
      id: data['id'] as String,
      createdAt: _parseTimestamp(data['created_at']),
      senderId: data['sender_id'] as String?,
      otherUserId: data['other_user_id'] as String?,
      otherUsername: data['other_username'] as String?,
      otherDisplayName: data['other_display_name'] as String?,
      otherAvatarUrl: data['other_avatar_url'] as String?,
      lastMessageContent: data['last_message_content'] as String?,
      lastMessageAt: data['last_message_at'] != null
          ? _parseTimestamp(data['last_message_at'])
          : null,
      unreadCount: (data['unread_count'] as int?) ?? 0,
      isAnonymous: data['is_anonymous'] as bool? ?? false,
      anonymousName: data['anonymous_name'] as String?,
      anonymousAvatar: data['anonymous_avatar'] as String?,
      status: data['status'] == 'ended'
          ? RoomStatus.ended
          : (data['status'] == 'pending' ? RoomStatus.pending : RoomStatus.active),
      endedBy: data['ended_by'] as String?,
      revealRequests: data['reveal_requests'] != null 
          ? Map<String, bool>.from(data['reveal_requests'] as Map)
          : const {},
      isSaveChatAllowed: data['is_save_chat_allowed'] as bool? ?? false,
      isScreenshotAllowed: data['is_screenshot_allowed'] as bool? ?? false,
      saveChatRequests: data['save_chat_requests'] != null
          ? Map<String, String>.from(data['save_chat_requests'] as Map)
          : const {},
      screenshotRequests: data['screenshot_requests'] != null
          ? Map<String, String>.from(data['screenshot_requests'] as Map)
          : const {},
      secretHints: data['secret_hints'] != null
          ? Map<String, dynamic>.from(data['secret_hints'] as Map)
          : const {},
      vibe: data['vibe'] != null
          ? Map<String, dynamic>.from(data['vibe'] as Map)
          : const {},
      isFlash: data['is_flash'] as bool? ?? false,
      flashExpiresAt: data['flash_expires_at'] != null
          ? _parseTimestamp(data['flash_expires_at'])
          : null,
      flashVerdict: data['flash_verdict'] != null
          ? Map<String, String>.from(data['flash_verdict'] as Map)
          : const {},
      flashMood: data['flash_mood'] as String?,
      isFlare: data['is_flare'] as bool? ?? false,
    );
  }

  /// Legacy fromJson kept for compatibility.
  factory RoomModel.fromJson(Map<String, dynamic> json) {
    return RoomModel.fromFirestore(json);
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.parse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return DateTime.now();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoomModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'RoomModel(id: $id, other: ${isAnonymous ? anonymousName : otherUsername}, status: $status)';
}
