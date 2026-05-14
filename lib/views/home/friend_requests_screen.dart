import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../models/friend_request_model.dart';
import '../../viewmodels/friend_viewmodel.dart';
import '../../widgets/common/app_empty_state.dart';
import '../../widgets/common/app_loading_indicator.dart';

class FriendRequestsScreen extends ConsumerWidget {
  const FriendRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final friendState = ref.watch(friendViewModelProvider);
    final vm = ref.read(friendViewModelProvider.notifier);

    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      appBar: AppBar(
        title: const Text('Friend Requests'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: _buildBody(friendState, vm),
    );
  }

  Widget _buildBody(FriendState state, FriendViewModel vm) {
    if (state.isLoading && state.pendingRequests.isEmpty) {
      return const AppLoadingIndicator(message: 'Loading requests...');
    }

    if (state.pendingRequests.isEmpty) {
      return const AppEmptyState(
        title: 'No pending requests',
        subtitle: 'When someone adds you, they\'ll show up here.',
        icon: Icons.person_add_disabled_rounded,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      itemCount: state.pendingRequests.length,
      itemBuilder: (context, index) {
        final request = state.pendingRequests[index];
        return _RequestTile(
          request: request,
          onAccept: () => vm.acceptRequest(request),
          onReject: () => vm.rejectRequest(request.id),
        )
            .animate()
            .fadeIn(delay: Duration(milliseconds: 50 * index))
            .slideX(begin: 0.1, end: 0);
      },
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile({
    required this.request,
    required this.onAccept,
    required this.onReject,
  });

  final FriendRequestModel request;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spacingS),
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      ),
      child: Row(
        children: [
          // Avatar placeholder
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: AppTheme.primaryGradient,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
            child: Center(
              child: Text(
                (request.senderName ?? '?')[0].toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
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
                  request.senderName ?? 'Unknown',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '@${request.senderUsername ?? 'user'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Sent ${DateFormat.yMMMd().format(request.createdAt)}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppTheme.textMuted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),

          // Actions
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.check_circle_rounded, color: AppTheme.online),
                onPressed: onAccept,
              ),
              IconButton(
                icon: const Icon(Icons.cancel_rounded, color: AppTheme.destructive),
                onPressed: onReject,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
