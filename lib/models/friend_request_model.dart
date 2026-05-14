import 'package:cloud_firestore/cloud_firestore.dart';

enum FriendRequestStatus {
  pending,
  accepted,
  rejected;

  String get value => name;

  static FriendRequestStatus fromString(String value) {
    return FriendRequestStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => FriendRequestStatus.pending,
    );
  }
}

class FriendRequestModel {
  const FriendRequestModel({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.status,
    required this.createdAt,
    this.senderName,
    this.senderUsername,
  });

  final String id;
  final String senderId;
  final String receiverId;
  final FriendRequestStatus status;
  final DateTime createdAt;

  // Metadata for UI (optional but helpful)
  final String? senderName;
  final String? senderUsername;

  factory FriendRequestModel.fromJson(Map<String, dynamic> json, String id) {
    return FriendRequestModel(
      id: id,
      senderId: json['sender_id'] ?? '',
      receiverId: json['receiver_id'] ?? '',
      status: FriendRequestStatus.fromString(json['status'] ?? 'pending'),
      createdAt: (json['created_at'] as Timestamp?)?.toDate() ?? DateTime.now(),
      senderName: json['sender_name'],
      senderUsername: json['sender_username'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'sender_id': senderId,
      'receiver_id': receiverId,
      'status': status.value,
      'created_at': Timestamp.fromDate(createdAt),
      if (senderName != null) 'sender_name': senderName,
      if (senderUsername != null) 'sender_username': senderUsername,
    };
  }

  FriendRequestModel copyWith({
    String? id,
    String? senderId,
    String? receiverId,
    FriendRequestStatus? status,
    DateTime? createdAt,
    String? senderName,
    String? senderUsername,
  }) {
    return FriendRequestModel(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      receiverId: receiverId ?? this.receiverId,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      senderName: senderName ?? this.senderName,
      senderUsername: senderUsername ?? this.senderUsername,
    );
  }
}
