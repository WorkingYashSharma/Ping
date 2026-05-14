import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../models/room_model.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../viewmodels/friend_viewmodel.dart';
import '../../viewmodels/flare_viewmodel.dart';
import '../../widgets/common/app_empty_state.dart';
import '../../widgets/common/app_error_widget.dart';
import '../../widgets/common/app_loading_indicator.dart';
import '../../widgets/home/flare_banner.dart';
import '../../services/ephemeral_service.dart';
import '../../models/flare_model.dart';
import '../flare/flare_compose_sheet.dart';
import '../flare/flare_broadcast_overlay.dart';

/// Home screen — lists all active 1:1 rooms.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _isCatchingFlare = false;
  bool _showMatchFlash = false;
  Timer? _bannerRefreshTimer;
  final Set<String> _dissolvingRoomIds = {};
  final Map<String, RoomModel> _dissolvingRoomsData = {};

  @override
  void initState() {
    super.initState();
    // Load rooms on first build.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(roomViewModelProvider.notifier).loadRooms();

      if (mounted) {
        final rooms = ref.read(roomViewModelProvider).rooms;
        final ids = rooms.map((r) => r.id).toList();
        ref.read(ephemeralServiceProvider).watchRooms(ids);
      }
    });

    // Refresh the banner countdown every second
    _bannerRefreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _bannerRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roomState = ref.watch(roomViewModelProvider);
    final authState = ref.watch(authViewModelProvider);
    final flareState = ref.watch(flareViewModelProvider);

    ref.listen(roomViewModelProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }

      // Thanos Snap Detection for ephemeral rooms
      if (prev != null) {
        for (final oldRoom in prev.rooms) {
          final isStillThere = next.rooms.any((r) => r.id == oldRoom.id);
          if (!isStillThere) {
            _startThanosSnap(oldRoom);
          }
        }
      }

      // Update burn timer monitoring whenever rooms change
      final ids = next.rooms.map((r) => r.id).toList();
      ref.read(ephemeralServiceProvider).watchRooms(ids);
    });

    // Listen for flare state changes
    ref.listen(flareViewModelProvider, (prev, next) {
      // Handle catch success — navigate to flash chat
      if (next.matchedRoomId != null && next.matchedRoomId != prev?.matchedRoomId) {
        _triggerMatchFlash(next.matchedRoomId!);
      }

      // Handle errors
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }
    });


    // Show broadcast overlay if user is broadcasting
    final isBroadcasting = flareState.status == FlareUiStatus.broadcasting ||
        flareState.status == FlareUiStatus.caught ||
        flareState.status == FlareUiStatus.expired;

    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      appBar: isBroadcasting ? null : _buildAppBar(context, authState),
      body: Stack(
        children: [
          // Main content
          if (!isBroadcasting)
            RefreshIndicator(
              color: AppTheme.accentViolet,
              backgroundColor: AppTheme.surfaceCard,
              onRefresh: () => ref.read(roomViewModelProvider.notifier).loadRooms(),
              child: _buildBody(roomState, flareState),
            ),

          // Broadcast overlay (sender side)
          if (isBroadcasting)
            FlareBroadcastOverlay(
              message: flareState.myFlare?.message ?? '',
              color: flareState.myFlare?.color ?? '0xFFFF6B00',
              secondsRemaining: flareState.secondsRemaining,
              status: flareState.status == FlareUiStatus.caught
                  ? 'caught'
                  : flareState.status == FlareUiStatus.expired
                      ? 'expired'
                      : 'broadcasting',
              onCancel: () {
                ref.read(flareViewModelProvider.notifier).cancelBroadcast();
              },
            ),

          // Match Flash Overlay
          if (_showMatchFlash) _buildMatchFlashOverlay(),
        ],
      ),
      floatingActionButton: isBroadcasting ? null : _buildFab(context),
    );
  }

  void _triggerMatchFlash(String roomId) {
    setState(() => _showMatchFlash = true);
    HapticFeedback.heavyImpact();

    // Give time for the animation to play before navigating
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) {
        setState(() {
          _showMatchFlash = false;
          _isCatchingFlare = false;
        });
        ref.read(appThemeProvider.notifier).state = AppThemeMode.flash;
        context.push(AppRoutes.flashChatPath(roomId));
        ref.read(flareViewModelProvider.notifier).reset();
      }
    });
  }

  void _startThanosSnap(RoomModel room) {
    if (mounted) {
      setState(() {
        _dissolvingRoomIds.add(room.id);
        _dissolvingRoomsData[room.id] = room;
      });

      // Duration should match the animation in _RoomTile
      Future.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) {
          setState(() {
            _dissolvingRoomIds.remove(room.id);
            _dissolvingRoomsData.remove(room.id);
          });
        }
      });
    }
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AuthUiState authState,
  ) {
    return AppBar(
      centerTitle: false,
      title: Text(
        'Ping',
        style: GoogleFonts.outfit(
          fontSize: 24,
          fontWeight: FontWeight.w900,
          color: AppTheme.accentViolet,
          letterSpacing: 1.2,
        ),
      ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.1, end: 0),
      actions: [
        IconButton(
          icon: const Icon(Icons.search_rounded, size: 24),
          onPressed: () => context.push(AppRoutes.search),
        ),
        Consumer(
          builder: (context, ref, child) {
            final friendState = ref.watch(friendViewModelProvider);
            final count = friendState.pendingRequests.length;

            return Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.notifications_none_rounded, size: 24),
                  onPressed: () => context.push(AppRoutes.friendRequests),
                ),
                if (count > 0)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: AppTheme.destructive,
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 16,
                        minHeight: 16,
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ).animate().scale(curve: Curves.elasticOut, duration: 500.ms),
                  ),
              ],
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.people_outline_rounded, size: 24),
          onPressed: () => context.push(AppRoutes.friends),
        ),
        const SizedBox(width: 4),
        GestureDetector(
          onTap: () => context.push(AppRoutes.profile),
          child: Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.accentViolet.withValues(alpha: 0.3), width: 1),
            ),
            child: CircleAvatar(
              radius: 14,
              backgroundColor: AppTheme.surfaceElevated,
              backgroundImage: authState.currentUser?.avatarUrl != null 
                  ? NetworkImage(authState.currentUser!.avatarUrl!) 
                  : null,
              child: authState.currentUser?.avatarUrl == null 
                  ? Text(
                      (authState.currentUser?.username.isNotEmpty ?? false)
                          ? authState.currentUser!.username[0].toUpperCase()
                          : '?',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.accentViolet),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  // _handleSignOut removed as requested

  Widget _buildBody(RoomState roomState, FlareState flareState) {
    // Ensure we are watching the burn timers for all visible rooms.
    if (roomState.rooms.isNotEmpty) {
      final ids = roomState.rooms.map((r) => r.id).toList();
      ref.read(ephemeralServiceProvider).watchRooms(ids);
    }

    final displayRooms = roomState.rooms.where((r) => !r.isAnonymous).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildVibeActions(),

        // Incoming Flare Banner (receiver side)
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                axisAlignment: -1,
                child: child,
              ),
            );
          },
          child: (flareState.incomingFlare != null &&
                  flareState.incomingFlare!.status == FlareStatus.active &&
                  !flareState.incomingFlare!.isExpired)
              ? FlareBanner(
                  key: ValueKey(flareState.incomingFlare!.id),
                  flare: flareState.incomingFlare!,
                  isCatching: _isCatchingFlare,
                  onCatch: () async {
                    setState(() => _isCatchingFlare = true);
                    final success = await ref
                        .read(flareViewModelProvider.notifier)
                        .catchFlare(flareState.incomingFlare!.id);
                    if (!success && mounted) {
                      setState(() => _isCatchingFlare = false);
                      context.showSnack(
                        'Flare Extinguished. Someone else was faster! ⚡',
                        isError: true,
                      );
                    }
                  },
                  onDismiss: () {
                    ref.read(flareViewModelProvider.notifier).dismissIncoming();
                  },
                )
              : const SizedBox.shrink(),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Text(
            'CONVERSATIONS',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppTheme.textMuted,
              letterSpacing: 2,
            ),
          ),
        ),
        Expanded(
          child: _buildRoomsList(roomState, displayRooms),
        ),
      ],
    );
  }

  Widget _buildVibeActions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          const Expanded(child: _FlashToggle()),
          const SizedBox(width: 12),
          const Expanded(child: _AnonymousToggle()),
          const SizedBox(width: 12),
          Expanded(child: _FlareToggle(
            onTap: () {
              _showFlareCompose();
            },
          )),
        ],
      ),
    );
  }

  void _showFlareCompose() {
    final flareState = ref.read(flareViewModelProvider);
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black87,
        transitionDuration: const Duration(milliseconds: 400),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: FlareComposeSheet(
              canFire: flareState.canFire,
              cooldownRemaining: flareState.cooldownRemaining,
              onLaunch: (message, color) {
                Navigator.of(context).pop();
                ref.read(flareViewModelProvider.notifier).fireFlare(message, color);
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildRoomsList(RoomState roomState, List<RoomModel> displayRooms) {
    // Merge active rooms with dissolving rooms
    final allRooms = [...displayRooms];
    for (final id in _dissolvingRoomIds) {
      if (_dissolvingRoomsData.containsKey(id) && !allRooms.any((r) => r.id == id)) {
        allRooms.add(_dissolvingRoomsData[id]!);
      }
    }
    
    // Sort by last message at to keep list order stable
    allRooms.sort((a, b) {
      final aTime = a.lastMessageAt ?? a.createdAt;
      final bTime = b.lastMessageAt ?? b.createdAt;
      return bTime.compareTo(aTime);
    });

    if (roomState.isLoading && allRooms.isEmpty) {
      return const AppLoadingIndicator(message: 'Loading conversations...');
    }

    if (roomState.error != null && allRooms.isEmpty) {
      return AppErrorWidget(
        message: roomState.error!,
        onRetry: () => ref.read(roomViewModelProvider.notifier).loadRooms(),
      );
    }

    if (allRooms.isEmpty) {
      return AppEmptyState(
        title: 'No conversations yet',
        subtitle: 'Tap + to find someone and start a chat.',
        icon: Icons.chat_bubble_outline_rounded,
        action: ElevatedButton.icon(
          onPressed: () => context.push(AppRoutes.search),
          icon: const Icon(Icons.person_search_rounded, size: 18),
          label: const Text('Find People'),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: AppTheme.spacingS,
      ),
      itemCount: allRooms.length,
      itemBuilder: (context, index) {
        final room = allRooms[index];
        final isDissolving = _dissolvingRoomIds.contains(room.id);

        return _RoomTile(
              room: room,
              onTap: isDissolving ? () {} : () => context.push(AppRoutes.chatPath(room.id)),
              isDissolving: isDissolving,
            )
            .animate(target: isDissolving ? 0 : 1)
            .fadeIn(
              delay: isDissolving ? Duration.zero : Duration(milliseconds: 40 * index),
              duration: 300.ms,
            )
            .slideY(begin: isDissolving ? 0 : 0.05, end: 0);
      },
    );
  }

  Widget _buildFab(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        boxShadow: [
          BoxShadow(
            color: AppTheme.accentViolet.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: FloatingActionButton(
        onPressed: () => context.push(AppRoutes.search),
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
      ),
    );
  }

  Widget _buildMatchFlashOverlay() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Colors.black,
      child: Stack(
        children: [
          // White flash
          Container(color: Colors.white)
              .animate()
              .fadeOut(duration: 400.ms, curve: Curves.easeOut),

          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.bolt_rounded,
                  size: 160,
                  color: Color(0xFFFF6B00),
                )
                    .animate()
                    .scale(
                      begin: const Offset(0.5, 0.5),
                      end: const Offset(1.3, 1.3),
                      duration: 400.ms,
                      curve: Curves.elasticOut,
                    )
                    .then()
                    .shake(duration: 500.ms, hz: 12)
                    .shimmer(duration: 1.seconds, color: Colors.white),
                const SizedBox(height: 32),
                Text(
                  'FLARE MATCH',
                  style: GoogleFonts.outfit(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: const Color(0xFFFF6B00),
                    letterSpacing: 8,
                    shadows: [
                      const Shadow(
                        color: Color(0xFFFF6B00),
                        blurRadius: 40,
                      ),
                    ],
                  ),
                )
                    .animate()
                    .fadeIn(delay: 200.ms, duration: 400.ms)
                    .slideY(begin: 0.5, end: 0),
                const SizedBox(height: 12),
                Text(
                  'Entering Flash Chat...',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    color: Colors.white54,
                    fontWeight: FontWeight.w500,
                  ),
                ).animate().fadeIn(delay: 400.ms),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FlashToggle extends StatefulWidget {
  const _FlashToggle();

  @override
  State<_FlashToggle> createState() => _FlashToggleState();
}

class _FlashToggleState extends State<_FlashToggle> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () async {
          final prefs = await SharedPreferences.getInstance();
          final hasSeen = prefs.getBool('has_seen_flash_onboarding_v2') ?? false;
          if (context.mounted) {
            if (hasSeen) {
              context.push(AppRoutes.flashLobby);
            } else {
              context.push(
                AppRoutes.anonRules,
                extra: {
                  'nextRoute': AppRoutes.flashLobby,
                  'isFlash': true,
                },
              );
            }
          }
        },
        child: AnimatedContainer(
          duration: 300.ms,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFFFF6B00).withValues(alpha: _isHovered ? 0.2 : 0.1),
                const Color(0xFF0D0D1A),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFFF6B00).withValues(alpha: _isHovered ? 0.4 : 0.2),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF6B00).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.bolt_rounded,
                  size: 20,
                  color: Color(0xFFFF6B00),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'FLASH',
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1,
                ),
              ),
              Text(
                '90s Vibe',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFFF6B00).withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(
          duration: 2500.ms,
          color: const Color(0xFFFF6B00).withValues(alpha: 0.1),
          angle: 1,
        ),
      ),
    );
  }
}

class _AnonymousToggle extends StatefulWidget {
  const _AnonymousToggle();

  @override
  State<_AnonymousToggle> createState() => _AnonymousToggleState();
}

class _AnonymousToggleState extends State<_AnonymousToggle> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () async {
          final prefs = await SharedPreferences.getInstance();
          final hasSeen = prefs.getBool('has_seen_anon_onboarding_v2') ?? false;
          if (context.mounted) {
            if (hasSeen) {
              context.push(AppRoutes.anonymousLobby);
            } else {
              context.push(
                AppRoutes.anonRules,
                extra: {
                  'nextRoute': AppRoutes.anonymousLobby,
                  'isFlash': false,
                },
              );
            }
          }
        },
        child: AnimatedContainer(
          duration: 300.ms,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppTheme.accentViolet.withValues(alpha: _isHovered ? 0.2 : 0.1),
                const Color(0xFF0D0D1A),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppTheme.accentViolet.withValues(alpha: _isHovered ? 0.4 : 0.2),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.accentViolet.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.visibility_off_rounded,
                  size: 20,
                  color: AppTheme.accentViolet,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ANONYMOUS',
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1,
                ),
              ),
              Text(
                'Ghost Chat',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.accentViolet.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(
          duration: 2500.ms,
          color: AppTheme.accentViolet.withValues(alpha: 0.1),
          angle: 1,
        ),
      ),
    );
  }
}

// ── Flare Toggle ──

class _FlareToggle extends StatefulWidget {
  const _FlareToggle({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_FlareToggle> createState() => _FlareToggleState();
}

class _FlareToggleState extends State<_FlareToggle> {
  bool _isHovered = false;

  static const _flareColor = Color(0xFFFF006E); // Hot Pink / Neon Red

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: 300.ms,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                _flareColor.withValues(alpha: _isHovered ? 0.2 : 0.1),
                const Color(0xFF0D0D1A),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _flareColor.withValues(alpha: _isHovered ? 0.4 : 0.2),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _flareColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.rocket_launch_rounded,
                  size: 20,
                  color: _flareColor,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'FLARE',
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1,
                ),
              ),
              Text(
                'Broadcast',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: _flareColor.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        )
            .animate(onPlay: (c) => c.repeat())
            .shimmer(
              duration: 2500.ms,
              color: _flareColor.withValues(alpha: 0.1),
              angle: 1,
            ),
      ),
    );
  }
}

// ── Room Tile ──

class _RoomTile extends StatefulWidget {
  const _RoomTile({
    required this.room,
    required this.onTap,
    this.isDissolving = false,
  });

  final RoomModel room;
  final VoidCallback onTap;
  final bool isDissolving;

  @override
  State<_RoomTile> createState() => _RoomTileState();
}

class _RoomTileState extends State<_RoomTile> {
  late Timer _timer;

  @override
  void initState() {
    super.initState();
    // Update the "time ago" label every 10 seconds to keep it fresh.
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lastMessageAt = widget.room.lastMessageAt ?? widget.room.createdAt;

    final tileContent = Material(
      color: AppTheme.surfaceCard,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spacingM),
          child: Row(
            children: [
              // Avatar
              _RoomAvatar(room: widget.room),
              const SizedBox(width: AppTheme.spacingM),

              // Content
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name + time
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            widget.room.label,
                            style: Theme.of(context).textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          _formatTime(lastMessageAt),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),

                    // Last message + unread badge
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.room.lastMessageContent ?? 'No messages yet',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: widget.room.lastMessageContent != null
                                  ? AppTheme.textSecondary
                                  : AppTheme.textMuted,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (widget.room.unreadCount > 0)
                          _UnreadBadge(count: widget.room.unreadCount),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingS),
      child: widget.isDissolving
          ? _buildThanosSnapEffect(child: tileContent)
          : tileContent,
    );
  }

  Widget _buildThanosSnapEffect({required Widget child}) {
    return child
        .animate()
        .shimmer(
          duration: 1200.ms,
          color: Colors.white24,
          stops: [0, 0.5, 1],
        )
        .blur(
          begin: const Offset(0, 0),
          end: const Offset(20, 20),
          duration: 1500.ms,
          curve: Curves.easeIn,
        )
        .fadeOut(duration: 1200.ms, delay: 300.ms)
        .scale(
          begin: const Offset(1, 1),
          end: const Offset(0.9, 0.9),
          duration: 1500.ms,
        )
        .slideY(begin: 0, end: -0.2, duration: 1800.ms, curve: Curves.easeIn);
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m';
    if (diff.inDays < 1) return DateFormat.jm().format(dt);
    if (diff.inDays < 7) return DateFormat.E().format(dt);
    return DateFormat.MMMd().format(dt);
  }
}

class _RoomAvatar extends StatelessWidget {
  const _RoomAvatar({required this.room});

  final RoomModel room;

  @override
  Widget build(BuildContext context) {
    final otherUserId = room.otherUserId ?? '';
    return Hero(
      tag: 'avatar_$otherUserId',
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          gradient: AppTheme.primaryGradient,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm + 4),
        ),
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Text(
              room.label.isNotEmpty ? room.label[0].toUpperCase() : '?',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
