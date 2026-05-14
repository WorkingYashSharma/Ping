import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'dart:async';

import 'package:go_router/go_router.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../models/user_model.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../viewmodels/friend_viewmodel.dart';
import '../../viewmodels/user_search_viewmodel.dart';
import '../../widgets/common/app_empty_state.dart';
import '../../widgets/common/app_error_widget.dart';
import '../../widgets/common/app_loading_indicator.dart';

/// User search screen — find people to start a 1:1 chat.
///
/// Features:
/// - Live debounced search
/// - Empty / loading / error states
/// - Prevents self-chat (handled at repo level)
/// - Tapping a user triggers room creation (wired in Step 5)
class UserSearchScreen extends ConsumerStatefulWidget {
  const UserSearchScreen({super.key});

  @override
  ConsumerState<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends ConsumerState<UserSearchScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  StreamSubscription? _roomSubscription;

  @override
  void initState() {
    super.initState();
    // Auto-focus the search field on open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _roomSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(userSearchViewModelProvider);
    final vm = ref.read(userSearchViewModelProvider.notifier);

    // Show errors as snackbars.
    ref.listen(userSearchViewModelProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      appBar: AppBar(
        title: const Text('Find People'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: Column(
        children: [
          // ── Search Bar ──
          _buildSearchBar(vm),

          // ── Results ──
          Expanded(
            child: _buildBody(searchState, vm),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(UserSearchViewModel vm) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppTheme.spacingM,
        AppTheme.spacingS,
        AppTheme.spacingM,
        AppTheme.spacingM,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: AppTheme.accentViolet.withValues(alpha: 0.15),
        ),
      ),
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        onChanged: vm.onQueryChanged,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: InputDecoration(
          hintText: 'Search by username...',
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppTheme.textMuted,
            size: 22,
          ),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  color: AppTheme.textMuted,
                  onPressed: () {
                    _searchController.clear();
                    vm.clear();
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppTheme.spacingM,
            vertical: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(UserSearchState searchState, UserSearchViewModel vm) {
    // Not searched yet
    if (!searchState.hasSearched && !searchState.isLoading) {
      return const AppEmptyState(
        title: 'Search for someone',
        subtitle: 'Type a username to find people and start chatting.',
        icon: Icons.person_search_rounded,
      );
    }

    // Loading
    if (searchState.isLoading) {
      return const AppLoadingIndicator(message: 'Searching...');
    }

    // Error
    if (searchState.error != null) {
      return AppErrorWidget(
        message: searchState.error!,
        onRetry: vm.search,
      );
    }

    // No results
    if (searchState.isEmpty) {
      return const AppEmptyState(
        title: 'No users found',
        subtitle: 'Try a different username.',
        icon: Icons.search_off_rounded,
      );
    }

    // Results
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingM),
      itemCount: searchState.results.length,
      itemBuilder: (context, index) {
        final user = searchState.results[index];
        return _UserTile(
          user: user,
          onTap: () => _onUserTapped(user),
        )
            .animate()
            .fadeIn(
              delay: Duration(milliseconds: 50 * index),
              duration: 300.ms,
            )
            .slideX(begin: 0.05, end: 0);
      },
    );
  }

  Future<void> _onUserTapped(UserModel user) async {
    final isFriend = ref.read(friendViewModelProvider.notifier).isFriend(user.id);
    
    if (!isFriend) {
      // Not friends yet, send a request
      await ref.read(friendViewModelProvider.notifier).sendRequest(user.id);
      if (mounted) {
        context.showSnack('Friend request sent to @${user.username}');
      }
      return;
    }

    final vm = ref.read(roomViewModelProvider.notifier);
    final room = await vm.getOrCreateRoomModel(user.id);
    
    if (room != null && mounted) {
      context.push(AppRoutes.chatPath(room.id));
    }
  }
}

// ── User Tile ──

class _UserTile extends ConsumerWidget {
  const _UserTile({
    required this.user,
    required this.onTap,
  });

  final UserModel user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final friendState = ref.watch(friendViewModelProvider);
    final isFriend = friendState.friendIds.contains(user.id);
    final isPending = friendState.sentRequestIds.contains(user.id);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingS),
      child: Material(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Row(
              children: [
                // Avatar
                _UserAvatar(user: user),
                const SizedBox(width: AppTheme.spacingM),

                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.label,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${user.username}',
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),

                // Action
                if (!isFriend)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.spacingS + 4,
                      vertical: AppTheme.spacingXs + 2,
                    ),
                    decoration: BoxDecoration(
                      gradient: isPending ? null : AppTheme.primaryGradient,
                      color: isPending ? AppTheme.surfaceDark : null,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Text(
                      isPending ? 'Pending' : 'Add Friend',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontSize: 12,
                            color: isPending ? AppTheme.textSecondary : Colors.white,
                          ),
                    ),
                  )
                else
                  const Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.accentViolet, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.user});

  final UserModel user;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm + 4),
      ),
      child: Center(
        child: Text(
          user.label.isNotEmpty ? user.label[0].toUpperCase() : '?',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}
