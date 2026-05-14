import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/router/app_router.dart';
import '../../core/utils/logger.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../services/firebase_service.dart';

/// Wraps the app to show in-app banners for incoming chat invitations.
///
/// Listens to Firestore `rooms` collection for pending invites
/// where the current user is a participant but NOT the sender.
class InviteNotificationWrapper extends ConsumerStatefulWidget {
  const InviteNotificationWrapper({
    super.key,
    required this.child,
    required this.onAccept,
  });

  final Widget child;
  final void Function(String roomId) onAccept;

  @override
  ConsumerState<InviteNotificationWrapper> createState() =>
      _InviteNotificationWrapperState();
}

class _InviteNotificationWrapperState
    extends ConsumerState<InviteNotificationWrapper> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  final Set<String> _shownInvites = {};

  static const _tag = 'InviteNotification';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startListening();
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _startListening() {
    final currentUserId = ref.read(authViewModelProvider).currentUser?.id;
    if (currentUserId == null) return;

    final firestore = ref.read(firestoreProvider);

    _subscription = firestore
        .collection(AppConstants.collectionRooms)
        .where('participant_ids', arrayContains: currentUserId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snapshot) {
      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final data = change.doc.data();
          if (data == null) continue;

          final roomId = change.doc.id;
          final senderId = data['sender_id'] as String?;

          // Only show banner if this is an invite FROM someone else.
          if (senderId != null &&
              senderId != currentUserId &&
              !_shownInvites.contains(roomId)) {
            _shownInvites.add(roomId);
            _showInviteBanner(roomId, senderId);
          }
        }
      }
    }, onError: (e) {
      Log.e(_tag, 'Invite listener error', e);
    });
  }

  void _showInviteBanner(String roomId, String senderId) {
    if (!mounted) return;

    // Fetch sender info from Firestore.
    ref.read(firestoreProvider)
        .collection(AppConstants.collectionUsers)
        .doc(senderId)
        .get()
        .then((doc) {
      if (!mounted) return;

      final senderName = doc.exists
          ? (doc.data()?['display_name'] ?? doc.data()?['username'] ?? 'Someone')
          : 'Someone';

      ScaffoldMessenger.of(context).showMaterialBanner(
        MaterialBanner(
          padding: const EdgeInsets.all(16),
          backgroundColor: const Color(0xFF1A1A2E),
          content: Text(
            '$senderName invited you to chat!',
            style: const TextStyle(color: Colors.white),
          ),
          actions: [
            TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
              },
              child: const Text('Ignore', style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
                ref.read(roomViewModelProvider.notifier).acceptInvite(roomId);
                // Navigate to the chat room.
                widget.onAccept(roomId);
              },
              child: const Text('Accept',
                  style: TextStyle(color: Color(0xFF6C63FF))),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Re-listen when auth state changes.
    ref.listen(authViewModelProvider, (prev, next) {
      final wasAuth = prev?.isAuthenticated ?? false;
      final isAuth = next.isAuthenticated;

      if (isAuth && !wasAuth) {
        _subscription?.cancel();
        _shownInvites.clear();
        _startListening();
      } else if (!isAuth && wasAuth) {
        _subscription?.cancel();
        _shownInvites.clear();
      }
    });

    return widget.child;
  }
}
