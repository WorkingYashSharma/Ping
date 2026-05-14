import 'package:flutter/foundation.dart';

/// Status of a Flare broadcast.
enum FlareStatus { active, caught, expired }

/// Represents a single Flare broadcast.
///
/// A Flare is a 10-word message broadcast to all active users.
/// The first person to "catch" it is pulled into a Flash Chat
/// with the sender.
@immutable
class FlareModel {
  const FlareModel({
    required this.id,
    required this.senderId,
    required this.message,
    required this.color,
    required this.createdAt,
    this.status = FlareStatus.active,
    this.caughtBy,
    this.roomId,
  });

  final String id;
  final String senderId;
  final String message;
  final String color; // Hex color string e.g. '0xFFFF6B00'
  final int createdAt; // Milliseconds since epoch (server timestamp)
  final FlareStatus status;
  final String? caughtBy;
  final String? roomId;

  /// Whether this flare has expired (older than 60 seconds).
  bool get isExpired {
    final now = DateTime.now().millisecondsSinceEpoch;
    return now - createdAt > 60000;
  }

  /// Seconds remaining before this flare expires.
  int get secondsRemaining {
    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsed = now - createdAt;
    final remaining = 60 - (elapsed ~/ 1000);
    return remaining > 0 ? remaining : 0;
  }

  /// Create from RTDB snapshot data.
  factory FlareModel.fromRtdb(String id, Map<String, dynamic> data) {
    return FlareModel(
      id: id,
      senderId: data['sender_id'] as String? ?? '',
      message: data['message'] as String? ?? '',
      color: data['color'] as String? ?? '0xFFFF6B00',
      createdAt: data['created_at'] as int? ?? 0,
      status: _parseStatus(data['status'] as String?),
      caughtBy: data['caught_by'] as String?,
      roomId: data['room_id'] as String?,
    );
  }

  /// Convert to RTDB-writable map.
  Map<String, dynamic> toRtdb() {
    return {
      'sender_id': senderId,
      'message': message,
      'color': color,
      'created_at': createdAt,
      'status': status.name,
      'caught_by': caughtBy,
      'room_id': roomId,
    };
  }

  static FlareStatus _parseStatus(String? value) {
    switch (value) {
      case 'caught':
        return FlareStatus.caught;
      case 'expired':
        return FlareStatus.expired;
      default:
        return FlareStatus.active;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlareModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'FlareModel(id: $id, sender: $senderId, status: $status, msg: "$message")';
}
