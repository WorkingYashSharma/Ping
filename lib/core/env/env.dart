/// Environment configuration for the Ping app.
class Env {
  Env._();

  /// Deep link scheme for invite links.
  static const String deepLinkScheme = 'ping';

  /// Presence heartbeat interval.
  static const Duration heartbeatInterval = Duration(seconds: 8);

  /// Threshold before a room is eligible for burning.
  static const Duration burnThreshold = Duration(seconds: 60);
}
