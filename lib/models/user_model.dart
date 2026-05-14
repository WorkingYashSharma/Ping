import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Represents a user profile from the `users` table.
@immutable
class UserModel {
  const UserModel({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    required this.createdAt,
    required this.updatedAt,
    this.friendIds = const [],
    this.age,
    this.gender,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final int? age;
  final String? gender;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<String> friendIds;

  /// The name to display in the UI — falls back to username.
  String get label => (displayName != null && displayName!.isNotEmpty)
      ? displayName!
      : username;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as String,
      username: json['username'] as String,
      displayName: json['display_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      friendIds: List<String>.from(json['friend_ids'] ?? []),
      age: json['age'] as int?,
      gender: json['gender'] as String?,
    );
  }

  static DateTime _parseDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.parse(value);
    return DateTime.now();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'friend_ids': friendIds,
        'age': age,
        'gender': gender,
      };

  UserModel copyWith({
    String? username,
    String? displayName,
    String? avatarUrl,
    int? age,
    String? gender,
  }) {
    return UserModel(
      id: id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'UserModel(id: $id, username: $username)';
}
