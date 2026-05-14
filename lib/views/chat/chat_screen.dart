import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:ping/core/router/app_router.dart';
import 'package:ping/repositories/room_repository.dart';
import 'package:ping/widgets/common/app_dialog.dart';
import 'package:visibility_detector/visibility_detector.dart';
import '../../core/extensions/context_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../models/message_model.dart';
import '../../models/room_model.dart';
import '../../viewmodels/chat_viewmodel.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../viewmodels/presence_viewmodel.dart';
import '../../widgets/common/app_loading_indicator.dart';
import '../../widgets/common/app_error_widget.dart';
import 'package:flutter_screenshot_detect/flutter_screenshot_detect.dart';
import 'package:screen_protector/screen_protector.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../services/pdf_export_service.dart';
import 'widgets/standoff_overlay.dart';

/// 1:1 Chat screen with realtime messages.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocus = FocusNode();
  late PresenceViewModel _presenceVm;
  StreamSubscription? _roomSub;
  StreamSubscription? _screenshotSub;
  final FlutterScreenshotDetect _screenshotDetect = FlutterScreenshotDetect();
  bool _isExporting = false;
  bool _isAskingSecret = false;
  bool _isLeaving = false;
  bool _showResolution = false;
  Timer? _pulseTimer;
  StreamSubscription? _standoffSub;
  Map<String, dynamic> _standoffData = {};

  @override
  void initState() {
    super.initState();
    _presenceVm = ref.read(presenceViewModelProvider.notifier);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _presenceVm.enterRoom(widget.roomId);

      // Listen for room deletion (burn)
      _roomSub = ref
          .read(roomRepositoryProvider)
          .watchRoom(widget.roomId)
          .listen((doc) {
            if (!doc.exists && mounted) {
              _handleRoomBurned(null);
            } else if (doc.exists && mounted) {
              final data = doc.data()!;
              if (data['status'] == 'ended') {
                _handleRoomBurned(data['ended_by'] as String?);
              }
            }
          });

      _initScreenshotDetection();
      _initScreenshotProtection();

      _standoffSub = ref
          .read(roomRepositoryProvider)
          .watchStandoff(widget.roomId)
          .listen((data) {
            if (mounted) {
              setState(() => _standoffData = data);

              if (data['active'] == true &&
                  data['status'] == 'pending' &&
                  data['initiator_id'] != _presenceVm.currentUserId) {
                // New standoff requested by partner
                // We handle this via UI overlay in build()
              }
            }
          });
    });
  }

  Future<void> _initScreenshotProtection() async {
    final room = ref
        .read(roomViewModelProvider)
        .rooms
        .firstWhere(
          (r) => r.id == widget.roomId,
          orElse: () => RoomModel(
            id: widget.roomId,
            createdAt: DateTime.now(),
            isAnonymous: true,
          ),
        );
    if (room.isAnonymous && !room.isExAnonymous && !room.isScreenshotAllowed) {
      await ScreenProtector.preventScreenshotOn();
    } else {
      await ScreenProtector.preventScreenshotOff();
    }
  }

  Future<void> _initScreenshotDetection() async {
    final room = ref
        .read(roomViewModelProvider)
        .rooms
        .firstWhere(
          (r) => r.id == widget.roomId,
          orElse: () => RoomModel(
            id: widget.roomId,
            createdAt: DateTime.now(),
            isAnonymous: true,
          ),
        );

    if (room.isAnonymous || room.isExAnonymous) {
      _screenshotSub = _screenshotDetect.onScreenshot.listen((event) {
        _handleExportRequest(isScreenshot: true);
      });
    }
  }

  void _handleRoomBurned(String? endedBy) {
    if (ref.read(appThemeProvider) == AppThemeMode.anonymous) {
      final isMe =
          endedBy ==
          ref.read(chatViewModelProvider(widget.roomId).notifier).currentUserId;

      if (_isLeaving || isMe) {
        // Just go home quietly
        ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
        context.go(AppRoutes.home);
        return;
      }

      // Show resolution animation for the partner
      setState(() {
        _showResolution = true;
      });

      // Navigate home after a delay
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) {
          ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
          context.go(AppRoutes.home);
        }
      });

      // Clear any pending offline messages for this room
      ref
          .read(chatViewModelProvider(widget.roomId).notifier)
          .clearOfflineQueue();
    }
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _standoffSub?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();

    // Use Future.microtask to ensure the state update happens after the current frame
    // and use the captured notifier to avoid using 'ref' after disposal
    Future.microtask(() => _presenceVm.leaveRoom());
    _screenshotSub?.cancel();
    ScreenProtector.preventScreenshotOff();

    super.dispose();
  }

  // removed deactivate() to prevent Riverpod state modification errors during widget tree disposal phase.

  void _onScroll() {
    // Load more when user scrolls near the top (older messages).
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(chatViewModelProvider(widget.roomId).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatViewModelProvider(widget.roomId));
    final vm = ref.read(chatViewModelProvider(widget.roomId).notifier);
    final room = ref
        .watch(roomViewModelProvider)
        .rooms
        .firstWhere(
          (r) => r.id == widget.roomId,
          orElse: () => RoomModel(
            id: widget.roomId,
            createdAt: DateTime.now(),
            isAnonymous: ref.read(appThemeProvider) == AppThemeMode.anonymous,
          ),
        );

    ref.listen(chatViewModelProvider(widget.roomId), (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }

      // Check for secret hint eligibility (both users sent >= 4 messages)
      if (room.isAnonymous &&
          !room.isExAnonymous &&
          !room.hasRequestedReveal(vm.currentUserId)) {
        final prevMeCount =
            prev?.messages
                .where((m) => m.senderId == vm.currentUserId)
                .length ??
            0;
        final prevOtherCount =
            prev?.messages
                .where((m) => m.senderId != vm.currentUserId)
                .length ??
            0;
        final nextMeCount = next.messages
            .where((m) => m.senderId == vm.currentUserId)
            .length;
        final nextOtherCount = next.messages
            .where((m) => m.senderId != vm.currentUserId)
            .length;

        final wasEligible = prevMeCount >= 4 && prevOtherCount >= 4;
        final isEligible = nextMeCount >= 4 && nextOtherCount >= 4;

        if (!wasEligible && isEligible) {
          if (!room.secretHints.containsKey(vm.currentUserId) &&
              !room.secretHints.containsKey(room.otherUserId ?? '')) {
            context.showSnack(
              'You can now initiate a Reveal Stand-off by tapping the ? in + icon!',
              isError: false,
            );
          }
        }
      }
    });

    ref.listen(roomViewModelProvider, (prev, next) {
      final prevRoom = prev?.rooms.cast<RoomModel?>().firstWhere(
        (r) => r?.id == widget.roomId,
        orElse: () => null,
      );
      final nextRoom = next.rooms.cast<RoomModel?>().firstWhere(
        (r) => r?.id == widget.roomId,
        orElse: () => null,
      );

      if (prevRoom != null && nextRoom != null) {
        final partnerId = nextRoom.otherUserId;

        // Standoff handled via _standoffSub listener and UI overlay

        // Partner declined our reveal request
        if (partnerId != null &&
            nextRoom.isAnonymous &&
            nextRoom.hasDeclinedReveal(partnerId) &&
            !prevRoom.hasDeclinedReveal(partnerId) &&
            nextRoom.hasRequestedReveal(vm.currentUserId)) {
          context.showSnack(
            '${nextRoom.label} declined to reveal their identity.',
            isError: true,
          );
        }

        // If the room just became normal (identities revealed!)
        if (prevRoom.isAnonymous && !nextRoom.isAnonymous) {
          ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
          context.showSnack(
            'Identities Revealed! You are now chatting as yourself.',
            isError: false,
          );
          // Do not cancel screenshot detection if it is an ex-anonymous room
          if (!nextRoom.isExAnonymous) {
            _screenshotSub?.cancel();
          }
        }

        // Toggle native screenshot protection dynamically
        if (nextRoom.isAnonymous &&
            !nextRoom.isExAnonymous &&
            !nextRoom.isScreenshotAllowed) {
          ScreenProtector.preventScreenshotOn();
        } else {
          ScreenProtector.preventScreenshotOff();
        }

        // Handle Export Requests (Save Chat or Screenshot)
        if (nextRoom.isAnonymous && partnerId != null) {
          // Partner requested an export
          if (nextRoom.hasPendingSaveChatRequestFrom(partnerId) &&
              !prevRoom.hasPendingSaveChatRequestFrom(partnerId)) {
            _showExportRequestDialog(nextRoom, partnerId, isScreenshot: false);
          }
          if (nextRoom.hasPendingScreenshotRequestFrom(partnerId) &&
              !prevRoom.hasPendingScreenshotRequestFrom(partnerId)) {
            _showExportRequestDialog(nextRoom, partnerId, isScreenshot: true);
          }

          // Partner responded to our request
          if (prevRoom.hasPendingSaveChatRequestFrom(vm.currentUserId)) {
            final status = nextRoom.saveChatRequests[vm.currentUserId];
            if (status == 'accepted') {
              context.showSnack(
                'Permission granted! Tap the download icon to save the chat.',
                isError: false,
              );
              ref
                  .read(roomRepositoryProvider)
                  .resetChatExportRequest(
                    widget.roomId,
                    vm.currentUserId,
                    isScreenshot: false,
                  );
            } else if (status == 'rejected') {
              context.showSnack(
                'Partner declined to save the chat.',
                isError: true,
              );
              ref
                  .read(roomRepositoryProvider)
                  .resetChatExportRequest(
                    widget.roomId,
                    vm.currentUserId,
                    isScreenshot: false,
                  );
            }
          }

          if (prevRoom.hasPendingScreenshotRequestFrom(vm.currentUserId)) {
            final status = nextRoom.screenshotRequests[vm.currentUserId];
            if (status == 'accepted') {
              context.showSnack(
                'Screenshot permission granted! You can now take a screenshot normally.',
                isError: false,
              );
              ref
                  .read(roomRepositoryProvider)
                  .resetChatExportRequest(
                    widget.roomId,
                    vm.currentUserId,
                    isScreenshot: true,
                  );
            } else if (status == 'rejected') {
              context.showSnack(
                'Partner declined your screenshot request.',
                isError: true,
              );
              ref
                  .read(roomRepositoryProvider)
                  .resetChatExportRequest(
                    widget.roomId,
                    vm.currentUserId,
                    isScreenshot: true,
                  );
            }
          }
        }

        // ── Secret Hints logic ──
        if (nextRoom.isAnonymous && partnerId != null) {
          // 1. Partner requested a hint from me
          if (nextRoom.hasPendingSecretHintRequestFrom(partnerId) &&
              !prevRoom.hasPendingSecretHintRequestFrom(partnerId)) {
            _showPartnerSecretRequestBottomSheet(nextRoom, partnerId);
          }

          // 2. Partner approved my hint request
          if (nextRoom.hasApprovedSecretHintFor(vm.currentUserId) &&
              !prevRoom.hasApprovedSecretHintFor(vm.currentUserId)) {
            setState(() => _isAskingSecret = true);
            context.showSnack('Partner approved! Type your secret question.');
          }

          // 3. Partner declined my hint request
          if (nextRoom.hasDeclinedSecretHintFor(vm.currentUserId) &&
              !prevRoom.hasDeclinedSecretHintFor(vm.currentUserId)) {
            context.showSnack(
              'Partner declined to answer a secret.',
              isError: true,
            );
            ref
                .read(roomRepositoryProvider)
                .resetSecretHint(widget.roomId, vm.currentUserId);
          }

          // 4. Partner asked a question
          if (nextRoom.hasSecretQuestionFrom(partnerId) &&
              !prevRoom.hasSecretQuestionFrom(partnerId)) {
            // Handled by inline Secret Bubble and prompt
          }

          // 5. Partner answered my question
          if (nextRoom.hasSecretAnswerFor(vm.currentUserId) &&
              !prevRoom.hasSecretAnswerFor(vm.currentUserId)) {
            // Handled by inline Glowing Secret Bubble
          }

          // ── Vibe Pulse Logic ──
          if (nextRoom.bothPulsing && !prevRoom.bothPulsing) {
            _triggerConnectionPulse();
          }
        }
      }
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final confirmed = await _handleBack(room);
        if (confirmed) {
          navigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: room.isAnonymous
            ? Theme.of(context).scaffoldBackgroundColor
            : AppTheme.surfaceDark,
        appBar: _showResolution ? null : _buildAppBar(context, room),
        body: Stack(
          children: [
            // Mood Background
            // Mood Background (Ambient lighting based on vibes)
            _buildMoodBackground(room, vm.currentUserId),

            Column(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      if (!_showResolution &&
                          room.isAnonymous &&
                          !room.isExAnonymous &&
                          _standoffData['active'] != true &&
                          !room.hasDeclinedReveal(vm.currentUserId) &&
                          !room.hasDeclinedReveal(room.otherUserId ?? '') &&
                          chatState.messages
                                  .where((m) => m.senderId == vm.currentUserId)
                                  .length >=
                              4 &&
                          chatState.messages
                                  .where((m) => m.senderId != vm.currentUserId)
                                  .length >=
                              4)
                        _buildDropMaskBanner(room, vm),
                      // Messages
                      Expanded(child: _buildMessageList(chatState, vm, room)),
                    ],
                  ),
                ),
                // Input bar pinned at the bottom
                if (!_showResolution)
                  _ChatInputBar(
                        controller: _messageController,
                        focusNode: _inputFocus,
                        isSecretMode: _isAskingSecret,
                        replyingTo: chatState.replyingTo,
                        editingMessage: chatState.editingMessage,
                        onCancelReply: () => vm.setReplyingTo(null),
                        onCancelEdit: () {
                          vm.setEditingMessage(null);
                          _messageController.clear();
                        },
                        onSecretTap:
                            (room.isAnonymous &&
                                !room.isExAnonymous &&
                                chatState.messages
                                        .where(
                                          (m) => m.senderId == vm.currentUserId,
                                        )
                                        .length >=
                                    4 &&
                                chatState.messages
                                        .where(
                                          (m) => m.senderId != vm.currentUserId,
                                        )
                                        .length >=
                                    4)
                            ? () => _requestSecret(room, vm)
                            : null,
                        onVibeTap: () => _showMoodPicker(room, vm.currentUserId),
                        onPulseHold: (active) =>
                            _handlePulseHold(room, vm.currentUserId, active),
                        onSend: () => _handleSend(vm, room, chatState),
                      )
                      .animate()
                      .fadeIn(delay: 200.ms, duration: 400.ms)
                      .slideY(begin: 0.1, end: 0),
              ],
            ),

            // Connection Spark Animation
            if (room.bothPulsing)
              IgnorePointer(
                child: Center(
                  child:
                      const Icon(
                            Icons.favorite,
                            color: Colors.pinkAccent,
                            size: 120,
                          )
                          .animate(
                            onPlay: (controller) =>
                                controller.repeat(reverse: true),
                          )
                          .scale(
                            begin: const Offset(0.8, 0.8),
                            end: const Offset(1.2, 1.2),
                            duration: 600.ms,
                          )
                          .shimmer(duration: 1.seconds, color: Colors.white)
                          .blur(
                            begin: const Offset(0, 0),
                            end: const Offset(10, 10),
                          ),
                ),
              ),

            // Standoff Overlay
            if (room.isAnonymous &&
                !room.isExAnonymous &&
                _standoffData['active'] == true)
              StandoffOverlay(
                room: room,
                currentUserId: vm.currentUserId,
                onComplete: () {
                  ref
                      .read(roomRepositoryProvider)
                      .forceRevealIdentity(widget.roomId);
                },
                onDecline: (resolvedBy) {
                  if (resolvedBy != null && resolvedBy != vm.currentUserId) {
                    context.showSnack(
                      'Identity reveal declined.',
                      isError: true,
                    );
                  }
                  // Mark as declined in Firestore to hide banners
                  ref
                      .read(roomRepositoryProvider)
                      .declineIdentityReveal(room.id, vm.currentUserId);
                },
              ),

            // Resolution Overlay
            if (_showResolution) _buildResolutionOverlay(),
          ],
        ),
      ),
    );
  }

  Future<bool> _handleBack(RoomModel room) async {
    if (!room.isAnonymous) return true;

    final confirmed = await AppDialog.show(
      context,
      title: 'End Chat?',
      content: 'Exiting will delete this chat forever. Are you sure?',
      confirmText: 'End Chat',
      isDestructive: true,
    );

    if (confirmed == true) {
      if (!mounted) return false;
      final router = GoRouter.of(context);
      final myId = ref
          .read(chatViewModelProvider(widget.roomId).notifier)
          .currentUserId;

      setState(() => _isLeaving = true);
      await ref.read(roomRepositoryProvider).endRoom(widget.roomId, myId);

      if (!mounted) return false;
      await ref
          .read(chatViewModelProvider(widget.roomId).notifier)
          .clearOfflineQueue();
      ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
      router.go(AppRoutes.home);
      return false;
    }
    return false;
  }

  void _showExportRequestDialog(
    RoomModel room,
    String partnerId, {
    required bool isScreenshot,
  }) async {
    final title = isScreenshot ? 'Screenshot Detected' : 'Save Chat Request';
    final content = isScreenshot
        ? '${room.label} tried to take a screenshot and wants to save this chat. Do you allow them to save a copy?'
        : '${room.label} wants to save a copy of this chat. Do you allow it?';

    final confirmed = await AppDialog.show(
      context,
      title: title,
      content: content,
      confirmText: 'Allow',
      cancelText: 'Decline',
    );

    if (mounted) {
      await ref
          .read(roomRepositoryProvider)
          .respondToChatExport(
            room.id,
            partnerId,
            confirmed == true,
            isScreenshot: isScreenshot,
          );
    }
  }

  Future<void> _handleExportRequest({required bool isScreenshot}) async {
    final vm = ref.read(chatViewModelProvider(widget.roomId).notifier);
    final room = ref
        .read(roomViewModelProvider)
        .rooms
        .firstWhere((r) => r.id == widget.roomId);

    // For Screenshots: We just want to enable native screenshots, never generate PDF.
    if (isScreenshot) {
      if (room.isScreenshotAllowed || room.isExAnonymous) return;

      context.showSnack(
        'Asking partner for screenshot permission...',
        isError: false,
      );
      await ref
          .read(roomRepositoryProvider)
          .requestChatExport(room.id, vm.currentUserId, isScreenshot: true);
      return;
    }

    // For Save Chat (PDF):
    // 1. Normal rooms: Always allow without permission
    // 2. Anonymous rooms: Only if already allowed or Ex-Anonymous
    if (!room.isAnonymous || room.isSaveChatAllowed || room.isExAnonymous) {
      _generateAndSharePdf(room, isScreenshot: false);
      return;
    }

    // Otherwise, request permission for Save Chat (Anonymous rooms only)
    context.showSnack(
      'Asking partner for permission to save chat...',
      isError: false,
    );
    await ref
        .read(roomRepositoryProvider)
        .requestChatExport(room.id, vm.currentUserId, isScreenshot: false);
  }

  Future<void> _generateAndSharePdf(
    RoomModel room, {
    required bool isScreenshot,
  }) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);

    final vm = ref.read(chatViewModelProvider(widget.roomId).notifier);

    try {
      context.showSnack('Generating PDF...', isError: false);
      await ref
          .read(pdfExportServiceProvider)
          .exportAndShareChat(
            roomId: room.id,
            currentUserId: vm.currentUserId,
            partnerName: room.label,
          );

      // Reset request status
      await ref
          .read(roomRepositoryProvider)
          .resetChatExportRequest(
            room.id,
            vm.currentUserId,
            isScreenshot: isScreenshot,
          );
    } catch (e) {
      if (mounted) context.showSnack('Failed to export chat', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Widget _buildDropMaskBanner(RoomModel room, ChatViewModel vm) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      color: AppTheme.surfaceCard,
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'You\'ve chatted enough to drop the masks!',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
              minimumSize: const Size(0, 32),
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              final confirmed = await AppDialog.show(
                context,
                title: 'Initiate Stand-off?',
                content:
                    'Both of you must hold the reveal button simultaneously to drop masks. Are you ready?',
                confirmText: 'Let\'s Go',
                cancelText: 'Cancel',
              );
              if (confirmed == true && mounted) {
                await ref
                    .read(presenceServiceProvider)
                    .initiateStandoff(room.id);
              }
            },
            child: const Text(
              'Drop Mask',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, RoomModel room) {
    final partnerPresenceAsync = ref.watch(
      partnerPresenceProvider(widget.roomId),
    );

    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () async {
          final navigator = Navigator.of(context);
          final shouldPop = await _handleBack(room);
          if (shouldPop) {
            navigator.pop();
          }
        },
      ),
      titleSpacing: 0,
      title: InkWell(
        onTap: !room.isAnonymous && room.otherUserId != null
            ? () => context.push(AppRoutes.userProfilePath(room.otherUserId!))
            : null,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              // Avatar
              Hero(
                tag:
                    'avatar_${room.otherUserId ?? (room.isAnonymous ? "anon" : "")}',
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: room.isAnonymous
                        ? null
                        : AppTheme.primaryGradient,
                    color: room.isAnonymous
                        ? Theme.of(context).colorScheme.primary
                        : null,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Center(
                    child: Material(
                      color: Colors.transparent,
                      child: Text(
                        room.label.isNotEmpty
                            ? room.label[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                          color: room.isAnonymous ? Colors.black : Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Name & Status
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      room.label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: room.isAnonymous
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!room.isAnonymous)
                      partnerPresenceAsync.when(
                        data: (presence) {
                          if (presence == null) return const SizedBox.shrink();
                          final isOnline = presence.isReallyActive;
                          return Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: isOnline
                                      ? AppTheme.online
                                      : AppTheme.textMuted,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isOnline ? 'Online' : 'Offline',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      fontSize: 10,
                                      color: isOnline
                                          ? AppTheme.online
                                          : AppTheme.textMuted,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ],
                          );
                        },
                        loading: () => const SizedBox.shrink(),
                        error: (err, stack) => const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.05, end: 0),
      actions: [
        IconButton(
          icon: _isExporting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_rounded),
          onPressed: _isExporting
              ? null
              : () => _handleExportRequest(isScreenshot: false),
          tooltip: 'Save Chat',
        ),
      ],
    );
  }

  Widget _buildMessageList(
    ChatState chatState,
    ChatViewModel vm,
    RoomModel room,
  ) {
    if (chatState.isLoading) {
      return const AppLoadingIndicator(message: 'Loading messages...');
    }

    if (chatState.error != null && chatState.messages.isEmpty) {
      return AppErrorWidget(
        message: chatState.error!,
        onRetry: () => vm.loadMore(),
      );
    }

    if (chatState.messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.chat_bubble_outline_rounded,
              color: AppTheme.textMuted,
              size: 48,
            ),
            const SizedBox(height: AppTheme.spacingM),
            Text(
              'Say hello! 👋',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: AppTheme.textSecondary),
            ),
          ],
        ),
      );
    }

    final secretCount = _getSecretBubbleCount(room, vm);

    return ListView.builder(
      controller: _scrollController,
      reverse: true, // Newest at bottom.
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: AppTheme.spacingS,
      ),
      itemCount:
          chatState.messages.length +
          (chatState.isLoadingMore ? 1 : 0) +
          secretCount,
      itemBuilder: (context, index) {
        // Show Secret Bubble at the very bottom (index 0 in reversed list)
        if (index < secretCount) {
          return _buildSecretBubble(room, vm);
        }

        final adjustedIndex = index - secretCount;

        // Loading indicator at the top (end of reversed list).
        if (adjustedIndex == chatState.messages.length) {
          return const Padding(
            padding: EdgeInsets.all(AppTheme.spacingM),
            child: AppLoadingIndicator(size: 18),
          );
        }

        final message = chatState.messages[adjustedIndex];
        final isMe = message.senderId == vm.currentUserId;

        // Show date separator if needed.
        final showDate = _shouldShowDate(chatState.messages, adjustedIndex);

        return Column(
          children: [
            if (showDate) _DateSeparator(date: message.createdAt),
            VisibilityDetector(
              key: Key('msg_${message.id}'),
              onVisibilityChanged: (info) {
                if (info.visibleFraction >= 0.8 && !isMe && !message.isSeen) {
                  vm.markSeen(message.id);
                }
              },
              child:
                  _MessageBubble(
                        message: message,
                        isMe: isMe,
                        isAnon:
                            (room.isAnonymous && !room.isExAnonymous) ||
                            room.isFlash,
                        currentUserId: vm.currentUserId,
                        partnerName: room.label,
                        onRetry: message.status == MessageStatus.failed
                            ? () => vm.retryMessage(message.id)
                            : null,
                        onReaction: (emoji) =>
                            vm.toggleReaction(message.id, emoji),
                        onReply: (m) => vm.setReplyingTo(m),
                        onEdit: (m) {
                          vm.setEditingMessage(m);
                          _messageController.text = m.content;
                          _inputFocus.requestFocus();
                        },
                        onDelete: (m) => _showDeleteDialog(
                          context,
                          vm,
                          m,
                          (room.isAnonymous && !room.isExAnonymous) ||
                              room.isFlash,
                        ),
                        onCopy: (m) {
                          Clipboard.setData(ClipboardData(text: m.content));
                          context.showSnack('Message copied to clipboard');
                        },
                      )
                      .animate()
                      .fadeIn(duration: 200.ms)
                      .slideY(
                        begin: isMe ? 0.1 : -0.1,
                        end: 0,
                        duration: 200.ms,
                      ),
            ),
          ],
        );
      },
    );
  }

  void _showDeleteDialog(
    BuildContext context,
    ChatViewModel vm,
    MessageModel message,
    bool isAnon,
  ) {
    if (isAnon) return;
    final bool isMe = message.senderId == vm.currentUserId;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete message?',
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          isMe
              ? 'Do you want to delete this message for everyone or just for yourself?'
              : 'This message will be deleted for you only.',
          style: GoogleFonts.outfit(color: Colors.white70, fontSize: 14),
        ),
        actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: GoogleFonts.outfit(color: AppTheme.accentViolet),
            ),
          ),
          TextButton(
            onPressed: () {
              vm.deleteMessage(message.id, forEveryone: false);
              Navigator.pop(context);
            },
            child: Text(
              'Delete for me',
              style: GoogleFonts.outfit(color: Colors.redAccent),
            ),
          ),
          if (isMe)
            TextButton(
              onPressed: () {
                vm.deleteMessage(message.id, forEveryone: true);
                Navigator.pop(context);
              },
              child: Text(
                'Delete for everyone',
                style: GoogleFonts.outfit(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMoodBackground(RoomModel room, String myId) {
    final partnerId = room.otherUserId;
    final myColorStr = room.getVibeColor(myId);
    final partnerColorStr = partnerId != null
        ? room.getVibeColor(partnerId)
        : null;

    final myColor = myColorStr != null
        ? Color(int.parse(myColorStr.replaceFirst('#', '0xFF')))
        : Colors.transparent;
    final partnerColor = partnerColorStr != null
        ? Color(int.parse(partnerColorStr.replaceFirst('#', '0xFF')))
        : Colors.transparent;

    return Positioned.fill(
      child: AnimatedContainer(
        duration: const Duration(seconds: 2),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              myColor.withValues(alpha: 0.15),
              partnerColor.withValues(alpha: 0.15),
            ],
          ),
        ),
      ),
    );
  }

  void _showMoodPicker(RoomModel room, String myId) {
    final colors = [
      {'name': 'Chill', 'color': '#2196F3'},
      {'name': 'Vibe', 'color': '#9C27B0'},
      {'name': 'Fire', 'color': '#F44336'},
      {'name': 'Zen', 'color': '#009688'},
      {'name': 'Happy', 'color': '#FFEB3B'},
      {'name': 'Deep', 'color': '#3F51B5'},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Set Your Vibe',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 20),
            GridView.count(
              shrinkWrap: true,
              crossAxisCount: 3,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              children: colors.map((c) {
                final color = Color(
                  int.parse((c['color'] as String).replaceFirst('#', '0xFF')),
                );
                final isSelected = room.getVibeColor(myId) == c['color'];
                return GestureDetector(
                  onTap: () {
                    ref
                        .read(roomRepositoryProvider)
                        .updateVibeColor(room.id, myId, c['color'] as String);
                    Navigator.pop(context);
                  },
                  child: Column(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(color: Colors.white, width: 3)
                              : null,
                          boxShadow: [
                            BoxShadow(
                              color: color.withValues(alpha: 0.4),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c['name'] as String,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  void _handlePulseHold(RoomModel room, String myId, bool active) {
    ref.read(roomRepositoryProvider).setPulse(room.id, myId, active);
    if (active) {
      debugPrint('Haptics: Medium Impact triggered (Pulse Start)');
      HapticFeedback.mediumImpact();
    } else {
      debugPrint('Haptics: Pulse End');
    }
  }

  void _triggerConnectionPulse() {
    _pulseTimer?.cancel();
    int count = 0;
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 600), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      debugPrint(
        'Haptics: Heavy Impact triggered (Connection Spark ${count + 1})',
      );
      HapticFeedback.heavyImpact();
      count++;
      if (count >= 5) timer.cancel();
    });
    context.showSnack('Connection Spark! ⚡', isError: false);
  }

  bool _shouldShowDate(List<MessageModel> messages, int index) {
    if (index == messages.length - 1) return true;
    final current = messages[index].createdAt;
    final next = messages[index + 1].createdAt;
    return current.day != next.day ||
        current.month != next.month ||
        current.year != next.year;
  }

  void _handleSend(ChatViewModel vm, RoomModel room, ChatState state) {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    if (_isAskingSecret) {
      ref
          .read(roomRepositoryProvider)
          .sendSecretQuestion(room.id, vm.currentUserId, text);
      setState(() => _isAskingSecret = false);
      context.showSnack('Secret question sent! Waiting for answer...');
    } else if (state.editingMessage != null) {
      vm.editMessage(state.editingMessage!.id, text);
    } else {
      vm.sendMessage(text);
    }
    _messageController.clear();
    _inputFocus.requestFocus();
  }

  // ── Secret Hint Logic & UI ──

  void _requestSecret(RoomModel room, ChatViewModel vm) async {
    final confirmed = await AppDialog.show(
      context,
      title: 'Ask a Secret?',
      content:
          'Send a request to your partner to ask them a personal question before dropping masks.',
      confirmText: 'Send Request',
      cancelText: 'Cancel',
    );
    if (confirmed == true && mounted) {
      await ref
          .read(roomRepositoryProvider)
          .requestSecretHint(room.id, vm.currentUserId);
      if (mounted) context.showSnack('Secret request sent!');
    }
  }

  int _getSecretBubbleCount(RoomModel room, ChatViewModel vm) {
    if (!room.isAnonymous) return 0;
    final partnerId = room.otherUserId;
    if (partnerId == null) return 0;

    // Show question to Partner B
    if (room.hasSecretQuestionFrom(partnerId)) return 1;
    // Show answer to User A
    if (room.hasSecretAnswerFor(vm.currentUserId)) return 1;

    return 0;
  }

  Widget _buildSecretBubble(RoomModel room, ChatViewModel vm) {
    final partnerId = room.otherUserId;
    if (partnerId == null) return const SizedBox();

    if (room.hasSecretQuestionFrom(partnerId)) {
      final question = room.getSecretQuestionFrom(partnerId) ?? '';
      return _buildSecretQuestionBubble(room, partnerId, question);
    }

    if (room.hasSecretAnswerFor(vm.currentUserId)) {
      final answer = room.getSecretAnswerFor(vm.currentUserId) ?? '';
      return _buildSecretAnswerBubble(room, vm.currentUserId, answer);
    }

    return const SizedBox();
  }

  Widget _buildSecretQuestionBubble(
    RoomModel room,
    String partnerId,
    String question,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.purple.shade900.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.purple.shade400, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.vpn_key_rounded, color: Colors.amber, size: 16),
              const SizedBox(width: 8),
              Text(
                'Secret Question from ${room.label}',
                style: const TextStyle(
                  color: Colors.amber,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            question,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () =>
                  _showAnswerSecretBottomSheet(room, partnerId, question),
              child: const Text(
                'Answer Secret',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.2, end: 0);
  }

  Widget _buildSecretAnswerBubble(RoomModel room, String myId, String answer) {
    return VisibilityDetector(
      key: Key('secret_answer_${room.id}'),
      onVisibilityChanged: (info) {
        if (info.visibleFraction >= 0.8 && mounted) {
          // "Burn" the secret after it's been read
          Future.delayed(const Duration(seconds: 5), () {
            if (mounted) {
              ref.read(roomRepositoryProvider).resetSecretHint(room.id, myId);
            }
          });
        }
      },
      child:
          Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.amber.withValues(alpha: 0.5),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.amber.withValues(alpha: 0.2),
                      blurRadius: 15,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.auto_awesome, color: Colors.amber, size: 16),
                        SizedBox(width: 8),
                        Text(
                          'The Secret Revealed!',
                          style: TextStyle(
                            color: Colors.amber,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      answer,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'This message will burn in 5 seconds...',
                      style: TextStyle(color: Colors.white54, fontSize: 10),
                    ),
                  ],
                ),
              )
              .animate()
              .shimmer(duration: 2.seconds)
              .fadeIn()
              .scale(begin: const Offset(0.95, 0.95)),
    );
  }

  void _showPartnerSecretRequestBottomSheet(RoomModel room, String partnerId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Icon(
              Icons.help_outline_rounded,
              color: Colors.purpleAccent,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              'Secret Question Request',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${room.label} wants to ask you a secret question. Do you allow them?',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      ref
                          .read(roomRepositoryProvider)
                          .respondToSecretHintRequest(
                            room.id,
                            partnerId,
                            false,
                          );
                    },
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purpleAccent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      ref
                          .read(roomRepositoryProvider)
                          .respondToSecretHintRequest(room.id, partnerId, true);
                    },
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  void _showAnswerSecretBottomSheet(
    RoomModel room,
    String partnerId,
    String question,
  ) {
    final controller = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${room.label} asks:',
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                question,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: controller,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Type your secret answer...',
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () {
                    if (controller.text.trim().isNotEmpty) {
                      Navigator.pop(context);
                      ref
                          .read(roomRepositoryProvider)
                          .sendSecretAnswer(
                            room.id,
                            partnerId,
                            controller.text.trim(),
                          );
                    }
                  },
                  child: const Text(
                    'Send Secret Answer',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResolutionOverlay() {
    return AnimatedContainer(
      duration: 500.ms,
      color: Colors.black.withValues(alpha: 0.9),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
                  Icons.exit_to_app_rounded,
                  size: 100,
                  color: Colors.white70,
                )
                .animate()
                .scale(
                  begin: const Offset(0.3, 0.3),
                  end: const Offset(1.2, 1.2),
                  duration: 600.ms,
                  curve: Curves.elasticOut,
                )
                .shimmer(duration: 1.seconds, color: Colors.white),

            const SizedBox(height: 32),

            Text(
              'PARTNER LEFT',
              style: GoogleFonts.outfit(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: 4,
                shadows: [
                  const Shadow(
                    color: Colors.white24,
                    blurRadius: 20,
                  ),
                ],
              ),
            ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.2, end: 0),

            const SizedBox(height: 16),

            Text(
              'The other user has ended the chat session.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 14, color: Colors.white54),
            ).animate().fadeIn(delay: 800.ms),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms);
  }
}

// ── Message Bubble ──

class _MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMe;
  final VoidCallback? onRetry;
  final Function(String) onReaction;
  final Function(MessageModel) onReply;
  final Function(MessageModel) onEdit;
  final Function(MessageModel) onDelete;
  final Function(MessageModel) onCopy;
  final bool isAnon;
  final String currentUserId;
  final String partnerName;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.onReaction,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onCopy,
    required this.currentUserId,
    required this.partnerName,
    this.isAnon = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Dismissible(
        key: Key('reply_${message.id}'),
        direction: DismissDirection.startToEnd,
        confirmDismiss: (_) async {
          onReply(message);
          return false;
        },
        background: Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: 20),
          child: const Icon(Icons.reply_rounded, color: AppTheme.accentViolet),
        ),
        child: GestureDetector(
          onDoubleTap: () {
            HapticFeedback.lightImpact();
            _showReactionPicker(context);
          },
          onLongPress: () {
            HapticFeedback.mediumImpact();
            _showMessageMenu(context);
          },
          child: Container(
            margin: EdgeInsets.only(
              bottom: AppTheme.spacingS,
              left: isMe ? 60 : 0,
              right: isMe ? 0 : 60,
            ),
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (message.replyToId != null) _buildQuotedMessage(),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTheme.spacingM,
                        vertical: AppTheme.spacingS + 2,
                      ),
                      decoration: BoxDecoration(
                        gradient: isMe ? AppTheme.primaryGradient : null,
                        color: isMe ? null : AppTheme.surfaceCard,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(AppTheme.radiusMd),
                          topRight: const Radius.circular(AppTheme.radiusMd),
                          bottomLeft: Radius.circular(
                            isMe ? AppTheme.radiusMd : 4,
                          ),
                          bottomRight: Radius.circular(
                            isMe ? 4 : AppTheme.radiusMd,
                          ),
                        ),
                        boxShadow: isMe
                            ? [
                                BoxShadow(
                                  color: AppTheme.accentViolet.withValues(
                                    alpha: 0.15,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        message.content,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: isMe ? Colors.white : AppTheme.textPrimary,
                        ),
                      ),
                    ),

                    // Reaction Badge
                    if (message.reactions.isNotEmpty)
                      Positioned(
                        bottom: -10,
                        right: isMe ? null : -10,
                        left: isMe ? -10 : null,
                        child: _ReactionBadge(reactions: message.reactions),
                      ),
                  ],
                ),

                const SizedBox(height: 4),

                // Status row
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Timestamp
                    Text(
                      _formatTime(message.createdAt),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: AppTheme.textMuted,
                      ),
                    ),

                    // Status indicator for own messages
                    if (isMe) ...[
                      const SizedBox(width: 4),
                      _StatusIcon(
                        status: message.status,
                        isDelivered: message.isDelivered,
                        isSeen: message.isSeen,
                      ),
                    ],

                    // Retry button
                    if (onRetry != null) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: onRetry,
                        child: const Icon(
                          Icons.refresh_rounded,
                          size: 14,
                          color: AppTheme.destructive,
                        ),
                      ),
                    ],

                    if (message.isEdited) ...[
                      const SizedBox(width: 4),
                      const Text(
                        '(edited)',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuotedMessage() {
    // WhatsApp style logic:
    // If the person who sent the original message is ME, show 'You'
    // Otherwise show their name/Partner
    final bool isOriginalMe = message.replyToSenderId == currentUserId;
    final String label = isOriginalMe ? 'You' : partnerName;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border: Border(
          left: BorderSide(
            color: isMe ? Colors.white70 : AppTheme.accentViolet,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: isMe ? Colors.white70 : AppTheme.accentViolet,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            message.replyToContent ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
    );
  }

  void _showReactionPicker(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Reactions',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, anim1, anim2) {
        return Material(
          color: Colors.transparent,
          child: Stack(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(color: Colors.transparent),
              ),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceCard.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.4),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: ['❤️', '👍', '😂', '😮', '😢', '🙏'].map((
                        emoji,
                      ) {
                        return GestureDetector(
                          onTap: () {
                            onReaction(emoji);
                            Navigator.pop(context);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 24),
                            ),
                          ),
                        ).animate().scale(
                          delay: 50.ms,
                          duration: 200.ms,
                          curve: Curves.easeOutBack,
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ).animate().scale(begin: const Offset(0.8, 0.8)).fadeIn(),
            ],
          ),
        );
      },
    );
  }

  void _showMessageMenu(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black.withValues(alpha: 0.75),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) {
        return _MessageContextMenu(
          message: message,
          isMe: isMe,
          isAnon: isAnon,
          onReaction: (emoji) {
            Navigator.pop(context);
            onReaction(emoji);
          },
          onReply: () {
            Navigator.pop(context);
            onReply(message);
          },
          onEdit: () {
            Navigator.pop(context);
            onEdit(message);
          },
          onDelete: () {
            Navigator.pop(context);
            onDelete(message);
          },
          onCopy: () {
            Navigator.pop(context);
            onCopy(message);
          },
        );
      },
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({
    required this.status,
    required this.isDelivered,
    required this.isSeen,
  });

  final MessageStatus status;
  final bool isDelivered;
  final bool isSeen;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case MessageStatus.pending:
        return const Icon(
          Icons.access_time_rounded,
          size: 13,
          color: AppTheme.textMuted,
        );
      case MessageStatus.failed:
        return const Icon(
          Icons.error_outline_rounded,
          size: 13,
          color: AppTheme.destructive,
        );
      case MessageStatus.sent:
        if (isSeen) {
          return const Icon(
            Icons.done_all_rounded,
            size: 13,
            color: AppTheme.accentBlue,
          );
        }
        if (isDelivered) {
          return const Icon(
            Icons.done_all_rounded,
            size: 13,
            color: AppTheme.textMuted,
          );
        }
        return const Icon(
          Icons.done_rounded,
          size: 13,
          color: AppTheme.textMuted,
        );
    }
  }
}

// ── Date Separator ──

class _DateSeparator extends StatelessWidget {
  const _DateSeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingM),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.spacingM,
            vertical: AppTheme.spacingXs,
          ),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: Text(
            _label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
        ),
      ),
    );
  }

  String get _label {
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Today';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (date.year == yesterday.year &&
        date.month == yesterday.month &&
        date.day == yesterday.day) {
      return 'Yesterday';
    }
    return '${date.day}/${date.month}/${date.year}';
  }
}

// ── Chat Input Bar ──

class _ChatInputBar extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final VoidCallback? onSecretTap;
  final VoidCallback? onVibeTap;
  final Function(bool)? onPulseHold;
  final bool isSecretMode;
  final MessageModel? replyingTo;
  final MessageModel? editingMessage;
  final VoidCallback? onCancelReply;
  final VoidCallback? onCancelEdit;

  const _ChatInputBar({
    required this.controller,
    required this.focusNode,
    required this.onSend,
    this.onSecretTap,
    this.onVibeTap,
    this.onPulseHold,
    this.isSecretMode = false,
    this.replyingTo,
    this.editingMessage,
    this.onCancelReply,
    this.onCancelEdit,
  });

  @override
  State<_ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<_ChatInputBar> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.replyingTo != null) _buildReplyPreview(),
        if (widget.editingMessage != null) _buildEditPreview(),
        Container(
          padding: EdgeInsets.only(
            left: AppTheme.spacingM,
            right: AppTheme.spacingS,
            top: AppTheme.spacingS,
            bottom: bottomPadding > 0 ? bottomPadding : AppTheme.spacingS,
          ),
          decoration: BoxDecoration(
            color: widget.isSecretMode
                ? Colors.purple.shade900.withValues(alpha: 0.95)
                : AppTheme.surfaceCard.withValues(alpha: 0.95),
            border: Border(
              top: BorderSide(
                color: widget.isSecretMode
                    ? Colors.amber.withValues(alpha: 0.3)
                    : AppTheme.accentViolet.withValues(alpha: 0.1),
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Action Menu (+)
              if (!widget.isSecretMode) ...[
                GestureDetector(
                  onTap: () => setState(() => _isExpanded = !_isExpanded),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: _isExpanded
                          ? AppTheme.accentViolet.withValues(alpha: 0.2)
                          : Colors.white.withValues(alpha: 0.05),
                      shape: BoxShape.circle,
                    ),
                    child: AnimatedRotation(
                      turns: _isExpanded ? 0.125 : 0, // 45 degrees
                      duration: 200.ms,
                      child: Icon(
                        Icons.add_rounded,
                        color: _isExpanded
                            ? AppTheme.accentViolet
                            : AppTheme.textSecondary,
                        size: 24,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],

              if (_isExpanded && !widget.isSecretMode) ...[
                // Mood Orb
                if (widget.onVibeTap != null)
                  GestureDetector(
                    onTap: widget.onVibeTap,
                    child: Container(
                      width: 28,
                      height: 28,
                      margin: const EdgeInsets.only(bottom: 8, right: 12),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(
                          colors: [
                            Colors.blue,
                            Colors.purple,
                            Colors.pink,
                            Colors.orange,
                            Colors.blue,
                          ],
                        ),
                      ),
                    ),
                  ).animate().scale(duration: 200.ms).fadeIn(),

                // Pulse
                if (widget.onPulseHold != null)
                  GestureDetector(
                    onLongPressStart: (_) => widget.onPulseHold!(true),
                    onLongPressEnd: (_) => widget.onPulseHold!(false),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      margin: const EdgeInsets.only(bottom: 8, right: 12),
                      child: Icon(
                        Icons.sensors_rounded,
                        color: Colors.pink.shade300,
                        size: 24,
                      ),
                    ),
                  ).animate().scale(duration: 200.ms, delay: 50.ms).fadeIn(),

                // Secret Hint
                if (widget.onSecretTap != null)
                  GestureDetector(
                    onTap: widget.onSecretTap,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      margin: const EdgeInsets.only(bottom: 8, right: 12),
                      child: Icon(
                        Icons.help_outline_rounded,
                        color: Colors.purple.shade300,
                        size: 24,
                      ),
                    ),
                  ).animate().scale(duration: 200.ms, delay: 100.ms).fadeIn(),
              ],

              // Text field
              Expanded(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: widget.isSecretMode
                        ? Colors.purple.shade800
                        : AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                    border: widget.isSecretMode
                        ? Border.all(color: Colors.amber.withValues(alpha: 0.5))
                        : null,
                  ),
                  child: TextField(
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => widget.onSend(),
                    maxLines: 4,
                    minLines: 1,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: widget.isSecretMode ? Colors.white : null,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.isSecretMode
                          ? 'Type your secret question...'
                          : 'Type a message...',
                      hintStyle: TextStyle(
                        color: widget.isSecretMode
                            ? Colors.white70
                            : AppTheme.textMuted,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTheme.spacingM,
                        vertical: AppTheme.spacingS + 4,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: AppTheme.spacingS),

              // Send button
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  gradient: widget.isSecretMode
                      ? LinearGradient(
                          colors: [Colors.amber, Colors.orange.shade700],
                        )
                      : AppTheme.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color:
                          (widget.isSecretMode
                                  ? Colors.amber
                                  : AppTheme.accentViolet)
                              .withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: IconButton(
                  onPressed: widget.onSend,
                  icon: const Icon(
                    Icons.send_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReplyPreview() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated.withValues(alpha: 0.95),
        border: const Border(
          left: BorderSide(color: AppTheme.accentViolet, width: 4),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Reply to Message',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.accentViolet,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.replyingTo!.content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.close_rounded,
              size: 20,
              color: AppTheme.textMuted,
            ),
            onPressed: widget.onCancelReply,
          ),
        ],
      ),
    ).animate().fadeIn(duration: 200.ms);
  }

  Widget _buildEditPreview() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated.withValues(alpha: 0.95),
        border: const Border(left: BorderSide(color: Colors.amber, width: 4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.edit_rounded, size: 16, color: Colors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Edit Message',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.amber,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.editingMessage!.content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.close_rounded,
              size: 20,
              color: AppTheme.textMuted,
            ),
            onPressed: widget.onCancelEdit,
          ),
        ],
      ),
    ).animate().fadeIn(duration: 200.ms);
  }
}

// ── Reactions UI ──

class _ReactionBadge extends StatelessWidget {
  const _ReactionBadge({required this.reactions});

  final Map<String, String> reactions;

  @override
  Widget build(BuildContext context) {
    // Unique emojis to display
    final emojis = reactions.values.toSet().toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceCard, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...emojis
              .take(3)
              .map((e) => Text(e, style: const TextStyle(fontSize: 12))),
          if (reactions.length > 1) ...[
            const SizedBox(width: 2),
            Text(
              '${reactions.length}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ],
      ),
    ).animate().scale(duration: 200.ms, curve: Curves.easeOutBack);
  }
}

class _MessageContextMenu extends StatelessWidget {
  final MessageModel message;
  final bool isMe;
  final bool isAnon;
  final Function(String) onReaction;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onCopy;

  const _MessageContextMenu({
    required this.message,
    required this.isMe,
    required this.isAnon,
    required this.onReaction,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Background dismiss area
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(color: Colors.transparent),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Quick Reactions
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCard.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: ['❤️', '👍', '😂', '😮', '😢', '🙏'].map((
                          emoji,
                        ) {
                          return GestureDetector(
                            onTap: () {
                              onReaction(emoji);
                              Navigator.pop(context);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 24),
                              ),
                            ),
                          ).animate().scale(
                            delay: 50.ms,
                            duration: 200.ms,
                            curve: Curves.easeOutBack,
                          );
                        }).toList(),
                      ),
                    ),
                  ).animate().scale(begin: const Offset(0.8, 0.8)).fadeIn(),

                  const SizedBox(height: 16),

                  // Action Menu
                  Container(
                        width: 220,
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceCard.withValues(alpha: 0.95),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.4),
                              blurRadius: 20,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _ContextMenuItem(
                              icon: Icons.reply_rounded,
                              label: 'Reply',
                              onTap: onReply,
                            ),
                            _ContextMenuItem(
                              icon: Icons.content_copy_rounded,
                              label: 'Copy',
                              onTap: onCopy,
                            ),
                            if (!isAnon &&
                                isMe) // Restrict editing in anon rooms
                              _ContextMenuItem(
                                icon: Icons.edit_rounded,
                                label: 'Edit',
                                onTap: onEdit,
                              ),
                            if (!isAnon) // Hide delete in anon/flash
                              _ContextMenuItem(
                                icon: Icons.delete_outline_rounded,
                                label: 'Delete',
                                isDestructive: true,
                                onTap: onDelete,
                              ),
                          ],
                        ),
                      )
                      .animate()
                      .scale(begin: const Offset(0.9, 0.9), delay: 50.ms)
                      .fadeIn(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContextMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;

  const _ContextMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: isDestructive ? Colors.redAccent : Colors.white,
                fontSize: 16,
              ),
            ),
            const Spacer(),
            Icon(
              icon,
              size: 20,
              color: isDestructive ? Colors.redAccent : Colors.white70,
            ),
          ],
        ),
      ),
    );
  }
}
