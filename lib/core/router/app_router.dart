import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../views/auth/login_screen.dart';
import '../../views/chat/chat_screen.dart';
import '../../views/home/home_screen.dart';
import '../../views/home/friend_requests_screen.dart';
import '../../views/home/friends_list_screen.dart';
import '../../views/search/user_search_screen.dart';
import '../../views/splash/splash_screen.dart';
import '../../views/profile/profile_screen.dart';
import '../../views/profile/user_profile_screen.dart';
import '../../views/anonymous/anonymous_lobby_screen.dart';
import '../../views/flash/flash_lobby_screen.dart';
import '../../views/flash/flash_chat_screen.dart';
import '../../views/onboarding/anon_rules_screen.dart';

/// Route path constants.
class AppRoutes {
  AppRoutes._();

  static const String splash = '/';
  static const String login = '/login';
  static const String home = '/home';
  static const String chat = '/chat/:roomId';
  static const String search = '/search';
  static const String friends = '/friends';
  static const String friendRequests = '/friend-requests';
  static const String profile = '/profile';
  static const String userProfile = '/user-profile/:userId';
  static const String anonymousLobby = '/anonymous-lobby';
  static const String flashLobby = '/flash-lobby';
  static const String flashChat = '/flash-chat/:roomId';
  static const String anonRules = '/anon-rules';

  /// Build the chat path with a specific room ID.
  static String chatPath(String roomId) => '/chat/$roomId';

  /// Build the user profile path.
  static String userProfilePath(String userId) => '/user-profile/$userId';

  /// Build the flash chat path.
  static String flashChatPath(String roomId) => '/flash-chat/$roomId';
}

/// Creates the [GoRouter] instance.
///
/// Auth-based redirect is handled by the SplashScreen + AuthViewModel
/// rather than GoRouter's redirect, because we need async session restore
/// which doesn't play well with synchronous redirect.
GoRouter createRouter() {
  return GoRouter(
    initialLocation: AppRoutes.splash,
    debugLogDiagnostics: true,
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.chat,
        builder: (context, state) {
          final roomId = state.pathParameters['roomId']!;
          return ChatScreen(roomId: roomId);
        },
      ),
      GoRoute(
        path: AppRoutes.search,
        builder: (context, state) => const UserSearchScreen(),
      ),
      GoRoute(
        path: AppRoutes.friends,
        builder: (context, state) => const FriendListScreen(),
      ),
      GoRoute(
        path: AppRoutes.friendRequests,
        builder: (context, state) => const FriendRequestsScreen(),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.userProfile,
        builder: (context, state) {
          final userId = state.pathParameters['userId']!;
          return UserProfileScreen(userId: userId);
        },
      ),
      GoRoute(
        path: AppRoutes.anonymousLobby,
        builder: (context, state) => const AnonymousLobbyScreen(),
      ),
      GoRoute(
        path: AppRoutes.flashLobby,
        builder: (context, state) => const FlashLobbyScreen(),
      ),
      GoRoute(
        path: AppRoutes.flashChat,
        builder: (context, state) {
          final roomId = state.pathParameters['roomId']!;
          return FlashChatScreen(roomId: roomId);
        },
      ),
      GoRoute(
        path: AppRoutes.anonRules,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final nextRoute = extra?['nextRoute'] as String? ?? AppRoutes.home;
          final isFlash = extra?['isFlash'] as bool? ?? false;
          return AnonRulesScreen(
            nextRoute: nextRoute,
            isFlash: isFlash,
          );
        },
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      body: Center(
        child: Text(
          'Page not found',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
    ),
  );
}
