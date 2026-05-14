/// App-wide constants.
///
/// Only truly global, immutable values go here.
/// Feature-specific constants belong in their respective services.
class AppConstants {
  AppConstants._();

  static const String appName = 'Ping';

  // ── Message types ──
  static const String messageTypeText = 'text';
  static const String messageTypeImage = 'image';
  static const String messageTypeSystem = 'system';

  // ── Firestore collection names ──
  static const String collectionUsers = 'users';
  static const String collectionRooms = 'rooms';
  static const String collectionFriends = 'friends';
  static const String collectionFriendRequests = 'friend_requests';
  static const String collectionAnonymousLobby = 'anonymous_lobby';
  static const String collectionFlashLobby = 'flash_lobby';

  // ── Realtime Database paths ──
  static const String rtdbMessages = 'messages';
  static const String rtdbPresence = 'presence';
  static const String rtdbRoomsMeta = 'rooms_meta';
  static const String rtdbFlares = 'flares';

  // ── Pagination ──
  static const int messagesPageSize = 30;

  // ── Search ──
  static const Duration searchDebounce = Duration(milliseconds: 400);
  static const int searchMinChars = 2;
}
