import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../models/user_model.dart';
import '../../viewmodels/friend_viewmodel.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/common/app_empty_state.dart';
import '../../widgets/common/app_loading_indicator.dart';

class FriendListScreen extends ConsumerWidget {
  const FriendListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      appBar: AppBar(
        title: const Text('My Friends'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: Consumer(
        builder: (context, ref, child) {
          final friendState = ref.watch(friendViewModelProvider);
          final friends = friendState.friends;

          if (friendState.isLoading && friends.isEmpty) {
            return const AppLoadingIndicator(message: 'Loading friends...');
          }
          
          if (friends.isEmpty) {
            return const AppEmptyState(
              title: 'No friends yet',
              subtitle: 'Start by adding some people from the search screen.',
              icon: Icons.people_outline_rounded,
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            itemCount: friends.length,
            itemBuilder: (context, index) {
              final friend = friends[index];
              return _FriendTile(
                user: friend,
                onTap: () => _openChat(context, ref, friend),
                onLongPress: () => _showRemoveFriendDialog(context, ref, friend),
              )
                  .animate()
                  .fadeIn(delay: Duration(milliseconds: 50 * index))
                  .slideX(begin: 0.1, end: 0);
            },
          );
        },
      ),
    );
  }

  Future<void> _openChat(BuildContext context, WidgetRef ref, UserModel user) async {
    final roomVm = ref.read(roomViewModelProvider.notifier);
    final room = await roomVm.getOrCreateRoomModel(user.id);
    if (room != null && context.mounted) {
      context.push(AppRoutes.chatPath(room.id));
    }
  }

  Future<void> _showRemoveFriendDialog(
    BuildContext context,
    WidgetRef ref,
    UserModel friend,
  ) async {
    // 1. Show dynamic confirmation dialog
    final confirmed = await AppDialog.show(
      context,
      title: 'Remove Friend?',
      content: 'Are you sure you want to remove ${friend.label} from your friends? '
          'This will also delete your chat history with them.',
      confirmText: 'Remove',
      isDestructive: true,
    );

    if (confirmed == true) {
      await ref.read(friendViewModelProvider.notifier).removeFriend(friend.id);
    }
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile({
    required this.user,
    required this.onTap,
    this.onLongPress,
  });

  final UserModel user;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spacingS),
      child: Material(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Row(
              children: [
                // Avatar
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: AppTheme.primaryGradient,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm + 4),
                  ),
                  child: Center(
                    child: Text(
                      user.label[0].toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppTheme.spacingM),

                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '@${user.username}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),

                const Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.accentViolet),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
