import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';

import '../../core/router/app_router.dart';
import '../../models/user_model.dart';
import '../../models/presence_model.dart';
import '../../viewmodels/friend_viewmodel.dart';
import '../../viewmodels/presence_viewmodel.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/common/app_loading_indicator.dart';
import '../../repositories/user_repository.dart';

class UserProfileScreen extends ConsumerWidget {
  const UserProfileScreen({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userProvider(userId));
    final presenceAsync = ref.watch(presenceProvider(userId));

    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      appBar: AppBar(
        title: const Text('Profile'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: userAsync.when(
        data: (user) => _buildBody(context, ref, user, presenceAsync.asData?.value),
        loading: () => const AppLoadingIndicator(message: 'Loading profile...'),
        error: (err, stack) => Center(
          child: Text('Error: $err', style: const TextStyle(color: Colors.white)),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    UserModel user,
    PresenceModel? presence,
  ) {
    final isOnline = presence?.isReallyActive ?? false;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.spacingL),
      child: Column(
        children: [
          const SizedBox(height: AppTheme.spacingL),
          // Avatar
          Center(
            child: Hero(
              tag: 'avatar_${user.id}',
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.accentViolet, width: 2),
                ),
                child: ClipOval(
                  child: Container(
                    color: AppTheme.surfaceCard,
                    child: Center(
                      child: Material(
                        color: Colors.transparent,
                        child: Text(
                          user.label[0].toUpperCase(),
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.accentViolet,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ).animate().fadeIn(duration: 400.ms).scale(begin: const Offset(0.9, 0.9)),

          const SizedBox(height: AppTheme.spacingL),

          // Name & Status
          Text(
            user.displayName ?? user.username,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ).animate().fadeIn(delay: 100.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),

          const SizedBox(height: AppTheme.spacingXs),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: isOnline ? AppTheme.online : AppTheme.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isOnline ? 'Online' : 'Offline',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: isOnline ? AppTheme.online : AppTheme.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ],
          ).animate().fadeIn(delay: 200.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),

          const SizedBox(height: AppTheme.spacingXxl),

          // Details Card
          _buildInfoCard(context, user).animate().fadeIn(delay: 300.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),

          const SizedBox(height: AppTheme.spacingXxl),

          // Actions
          Consumer(
            builder: (context, ref, child) {
              final friendState = ref.watch(friendViewModelProvider);
              final isFriend = ref.read(friendViewModelProvider.notifier).isFriend(user.id);
              final hasSentRequest = friendState.sentRequestIds.contains(user.id);

              if (isFriend) {
                return SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _handleRemoveFriend(context, ref, user),
                    icon: const Icon(Icons.person_remove_rounded, size: 20),
                    label: const Text('Remove Friend'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.destructive.withValues(alpha: 0.1),
                      foregroundColor: AppTheme.destructive,
                      side: BorderSide(color: AppTheme.destructive.withValues(alpha: 0.3)),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.1, end: 0);
              } else if (hasSentRequest) {
                return SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: null, // Disabled when pending
                    icon: const Icon(Icons.hourglass_empty_rounded, size: 20),
                    label: const Text('Request Sent'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.1, end: 0);
              } else {
                return SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      ref.read(friendViewModelProvider.notifier).sendRequest(user.id);
                    },
                    icon: const Icon(Icons.person_add_rounded, size: 20),
                    label: const Text('Add Friend'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accentViolet,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.1, end: 0);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, UserModel user) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingL),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        children: [
          _buildInfoRow(context, 'Username', '@${user.username}', Icons.alternate_email_rounded),
          const Divider(height: AppTheme.spacingXl, color: Colors.white10),
          _buildInfoRow(context, 'Age', '${user.age ?? "Not specified"}', Icons.calendar_today_rounded),
          const Divider(height: AppTheme.spacingXl, color: Colors.white10),
          _buildInfoRow(context, 'Gender', user.gender ?? 'Not specified', Icons.wc_rounded),
        ],
      ),
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: AppTheme.textSecondary, size: 20),
        const SizedBox(width: AppTheme.spacingM),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            Text(value, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ],
    );
  }

  Future<void> _handleRemoveFriend(BuildContext context, WidgetRef ref, UserModel user) async {
    final confirmed = await AppDialog.show(
      context,
      title: 'Remove Friend?',
      content: 'Are you sure you want to remove @${user.username} from your friends? Your chat history will also be burned.',
      confirmText: 'Remove',
      isDestructive: true,
    );

    if (confirmed == true) {
      await ref.read(friendViewModelProvider.notifier).removeFriend(user.id);
      if (context.mounted) {
        context.go(AppRoutes.home);
      }
    }
  }
}

final userProvider = FutureProvider.family<UserModel, String>((ref, userId) async {
  return ref.read(userRepositoryProvider).getUserById(userId);
});
