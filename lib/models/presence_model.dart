import 'package:flutter/foundation.dart';

/// Represents a user's presence state from Firebase RTDB.
@immutable
class PresenceModel {
  const PresenceModel({
    required this.userId,
    this.roomId,
    required this.isActive,
    required this.lastSeen,
    required this.updatedAt,
  });

  final String userId;
  final String? roomId;
  final bool isActive;
  final DateTime lastSeen;
  final DateTime updatedAt;

  /// Whether the user is actually active.
  /// With Firebase RTDB's native onDisconnect handler, this is simply the isActive flag.
  bool get isReallyActive {
    return isActive;
  }

  factory PresenceModel.fromJson(Map<String, dynamic> json) {
    return PresenceModel(
      userId: json['user_id'] as String,
      roomId: json['room_id'] as String?,
      isActive: json['is_active'] as bool? ?? false,
      lastSeen: _parseTimestamp(json['last_seen']),
      updatedAt: _parseTimestamp(json['updated_at']),
    );
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.parse(value);
    return DateTime.now();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PresenceModel &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          isActive == other.isActive &&
          lastSeen == other.lastSeen;

  @override
  int get hashCode => Object.hash(userId, isActive, lastSeen);

  @override
  String toString() =>
      'PresenceModel(userId: $userId, active: $isActive, room: $roomId)';
}
