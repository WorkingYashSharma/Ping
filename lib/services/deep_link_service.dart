import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../repositories/user_repository.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../viewmodels/room_viewmodel.dart';
import '../viewmodels/user_search_viewmodel.dart' hide userRepositoryProvider;

// ── Providers ──

final deepLinkServiceProvider = Provider<DeepLinkService>((ref) {
  return DeepLinkService(
    ref.watch(userRepositoryProvider),
    ref.read(roomViewModelProvider.notifier),
    ref.watch(authViewModelProvider).currentUser?.id,
  );
});

// ── Service ──

/// Handles incoming deep links (e.g. `ping://invite/<username>`).
class DeepLinkService {
  DeepLinkService(this._userRepo, this._roomVm, this._currentUserId);

  final UserRepository _userRepo;
  final RoomViewModel _roomVm;
  final String? _currentUserId;
  final _appLinks = AppLinks();

  static const _tag = 'DeepLinkService';
  StreamSubscription<Uri>? _sub;

  /// Start listening for incoming deep links.
  void start(void Function(String roomId) onChatJoined) {
    if (_currentUserId == null) return;

    _appLinks.getInitialLink().then((uri) {
      if (uri != null) {
        Log.i(_tag, 'Initial deep link: $uri');
        _handleUri(uri, onChatJoined);
      }
    });

    _sub = _appLinks.uriLinkStream.listen(
      (uri) async {
        Log.i(_tag, 'Received deep link: $uri');
        await _handleUri(uri, onChatJoined);
      },
      onError: (err) {
        Log.e(_tag, 'Deep link error: $err');
      },
    );
  }

  void stop() {
    _sub?.cancel();
  }

  Future<void> _handleUri(
    Uri uri,
    void Function(String roomId) onChatJoined,
  ) async {
    // Expected format: ping://invite/<username>
    if (uri.host == 'invite' && uri.pathSegments.isNotEmpty) {
      final username = uri.pathSegments.first;
      Log.i(_tag, 'Processing invite for username: $username');

      try {
        final users = await _userRepo.searchUsers(
          query: username,
          currentUserId: _currentUserId!,
        );

        final targetUser = users
            .where((u) => u.username.toLowerCase() == username.toLowerCase())
            .firstOrNull;

        if (targetUser == null) {
          Log.w(_tag, 'User not found or is self: $username');
          return;
        }

        final room = await _roomVm.getOrCreateRoomModel(targetUser.id);

        if (room != null) {
          Log.i(_tag, 'Successfully joined room via invite: ${room.id}');
          onChatJoined(room.id);
        }
      } catch (e) {
        Log.e(_tag, 'Failed to process invite', e);
      }
    }
  }
}
