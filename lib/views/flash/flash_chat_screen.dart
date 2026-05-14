import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ping/core/utils/logger.dart';
import 'package:ping/viewmodels/presence_viewmodel.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/extensions/context_extensions.dart';
import '../../models/message_model.dart';
import '../../models/room_model.dart';
import '../../viewmodels/flash_viewmodel.dart';
import '../../viewmodels/chat_viewmodel.dart';
import '../../viewmodels/room_viewmodel.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/common/app_loading_indicator.dart';

class FlashChatScreen extends ConsumerStatefulWidget {
  const FlashChatScreen({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<FlashChatScreen> createState() => _FlashChatScreenState();
}

class _FlashChatScreenState extends ConsumerState<FlashChatScreen>
    with TickerProviderStateMixin {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocus = FocusNode();

  // Track which messages have been "seen" and should dissolve
  final Set<String> _dissolvedMessages = {};
  bool _verdictSubmitted = false;
  bool _showResolution = false;
  String? _resolutionType; // 'kept' or 'burned'
  bool _hasShownFlareIntro = false;
  bool _isLeaving = false;

  StreamSubscription? _roomSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appThemeProvider.notifier).state = AppThemeMode.flash;
      ref.read(presenceViewModelProvider.notifier).enterRoom(widget.roomId);

      // If we entered directly (e.g. via Flare), start the flash session VM
      final flashVm = ref.read(flashViewModelProvider);
      if (flashVm.status == FlashStatus.idle) {
        ref.read(flashViewModelProvider.notifier).startFlareSession(widget.roomId);
      }

      // Watch room for verdict changes
      _roomSub = FirebaseFirestore.instance
          .collection('rooms')
          .doc(widget.roomId)
          .snapshots()
          .listen((doc) {
            if (!mounted) return;

            if (!doc.exists) {
              Log.w(
                'FlashChatScreen',
                'Room ${widget.roomId} deleted (burned). Leaving.',
              );
              _resolutionType = 'burned';
              _showResolution = true;
              setState(() {});
              Future.delayed(const Duration(seconds: 2), () {
                if (mounted) context.go(AppRoutes.home);
              });
              return;
            }
            final data = doc.data()!;
            final verdict = Map<String, dynamic>.from(
              data['flash_verdict'] ?? {},
            );
            final isFlash = data['is_flash'] as bool? ?? true;

            Log.d(
              'FlashChatScreen',
              'Room update for ${widget.roomId}. Verdicts: ${verdict.length}, isFlash: $isFlash, status: ${data['status']}',
            );

            // Instant burn trigger
            if (verdict.containsValue('burn') || data['status'] == 'ended') {
              if (_isLeaving) return; // We already left

              final isEnded = data['status'] == 'ended';
              Log.i(
                'FlashChatScreen',
                isEnded ? 'Partner ended the chat' : 'Flash session burned',
              );
              _showResolutionAnimation(isEnded ? 'ended' : 'burned');
              return;
            }

            // Keep trigger
            final allKept =
                verdict.length >= 2 && verdict.values.every((v) => v == 'keep');

            // Also trigger if the room is no longer flash (meaning someone already successfully kept it)
            if (allKept || !isFlash) {
              Log.i(
                'FlashChatScreen',
                'Flash session kept for ${widget.roomId}. allKept: $allKept, isFlash: $isFlash',
              );
              _showResolutionAnimation('kept');
            }
          });
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();
    _roomSub?.cancel();
    try {
      ref.read(presenceViewModelProvider.notifier).leaveRoom();
    } catch (_) {}
    super.dispose();
  }

  void _showResolutionAnimation(String type) {
    if (_showResolution) return;
    setState(() {
      _showResolution = true;
      _resolutionType = type;
    });

    HapticFeedback.heavyImpact();

    // Navigate after animation
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;

      if (type == 'kept') {
        ref.read(appThemeProvider.notifier).state = AppThemeMode.anonymous;
        ref.read(flashViewModelProvider.notifier).markKept();
        // Navigate to the regular chat (now a standard anonymous room)
        context.pushReplacement(AppRoutes.chatPath(widget.roomId));
      } else {
        ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
        ref.read(flashViewModelProvider.notifier).markBurned();
        context.go(AppRoutes.home);
      }
    });
  }

  void _handleSend(ChatViewModel vm, RoomModel room) {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    vm.sendMessage(text);
    _messageController.clear();

    // Auto-scroll
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(0, duration: 200.ms, curve: Curves.easeOut);
      }
    });
  }

  void _scheduleDissolve(String messageId) {
    if (_dissolvedMessages.contains(messageId)) return;
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _dissolvedMessages.add(messageId));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final flashState = ref.watch(flashViewModelProvider);
    final chatState = ref.watch(chatViewModelProvider(widget.roomId));
    final vm = ref.read(chatViewModelProvider(widget.roomId).notifier);
    final roomState = ref.watch(roomViewModelProvider);
    final room = roomState.rooms.firstWhere(
      (r) => r.id == widget.roomId,
      orElse: () => RoomModel(
        id: widget.roomId,
        createdAt: DateTime.now(),
        isAnonymous: true,
        isFlash: true,
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        // No leaving during a flash session!
        context.showSnack('Can\'t leave during Flash Vibe! ⚡', isError: true);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF080810),
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            // Dynamic gradient background
            _buildFlashBackground(flashState),

            // Main content
            SafeArea(
              child: Column(
                children: [
                  // Timer bar
                  _FlashTimer(
                    secondsRemaining: flashState.secondsRemaining,
                    totalSeconds: 90,
                    isFlare: room.isFlare,
                  ),

                  const SizedBox(height: 8),

                  // Partner info
                  _buildPartnerBar(room),

                  // Messages or Verdict
                  Expanded(
                    child:
                        flashState.status == FlashStatus.verdict &&
                            flashState.secondsRemaining <= 10
                        ? SingleChildScrollView(
                            child: _buildVerdictPhase(flashState),
                          )
                        : _buildMessageList(chatState, vm, room, flashState),
                  ),

                  // Input bar
                  if (flashState.status == FlashStatus.chatting)
                    _buildFlashInput(vm, room),
                ],
              ),
            ),

            // Resolution overlay
            if (_showResolution) _buildResolutionOverlay(),

            // Flare Intro Overlay
            if (room.isFlare && !_hasShownFlareIntro && !_showResolution)
              _buildFlareIntroOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildFlareIntroOverlay() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.bolt_rounded,
              size: 160,
              color: Color(0xFFFF6B00),
            )
                .animate(onPlay: (c) => c.forward())
                .scale(
                  begin: const Offset(0, 0),
                  end: const Offset(1.2, 1.2),
                  duration: 600.ms,
                  curve: Curves.elasticOut,
                )
                .then()
                .shake(duration: 400.ms, hz: 10)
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
                .fadeIn(delay: 400.ms, duration: 600.ms)
                .slideY(begin: 0.5, end: 0),
            const SizedBox(height: 12),
            Text(
              'A connection has been forged.',
              style: GoogleFonts.inter(
                fontSize: 16,
                color: Colors.white54,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
              ),
            ).animate().fadeIn(delay: 800.ms, duration: 600.ms),
          ],
        ),
      ),
    )
        .animate(
          onComplete: (_) {
            if (mounted) setState(() => _hasShownFlareIntro = true);
          },
        )
        .fadeOut(delay: 2.5.seconds, duration: 800.ms);
  }

  Widget _buildFlashBackground(FlashState flashState) {
    final progress = flashState.secondsRemaining / 90.0;
    final urgencyColor = Color.lerp(
      const Color(0xFFFF0000),
      const Color(0xFFFF6B00),
      progress,
    )!;

    return AnimatedContainer(
      duration: 1.seconds,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          colors: [
            urgencyColor.withValues(alpha: 0.08),
            const Color(0xFF080810),
          ],
          center: const Alignment(0, -0.5),
          radius: 1.5,
        ),
      ),
    );
  }

  Widget _buildPartnerBar(RoomModel room) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFF6B00), Color(0xFFFFB800)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                room.label.isNotEmpty ? room.label[0].toUpperCase() : '?',
                style: GoogleFonts.outfit(
                  color: Colors.black,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                room.label,
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Flash Vibe ⚡',
                style: GoogleFonts.inter(
                  color: const Color(0xFFFF6B00),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            onPressed: () async {
              final confirmed = await AppDialog.show(
                context,
                title: 'End Chat?',
                content: 'Are you sure you want to leave this session?',
                confirmText: 'Leave',
                isDestructive: true,
              );
              if (confirmed == true && mounted) {
                setState(() => _isLeaving = true);
                ref.read(flashViewModelProvider.notifier).leaveChat();
                ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
                context.go('/home');
              }
            },
            icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 22),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              padding: const EdgeInsets.all(8),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.1, end: 0);
  }

  Widget _buildMessageList(
    ChatState chatState,
    ChatViewModel vm,
    RoomModel room,
    FlashState flashState,
  ) {
    if (chatState.isLoading) {
      return const AppLoadingIndicator(message: 'Loading...');
    }

    if (chatState.messages.isEmpty) {
      return Center(
        child:
            Text(
                  'Say something quick! ⚡',
                  style: GoogleFonts.inter(color: Colors.white38, fontSize: 16),
                )
                .animate(onPlay: (c) => c.repeat(reverse: true))
                .fadeIn()
                .then()
                .fadeOut(duration: 2.seconds),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: chatState.messages.length,
      itemBuilder: (context, index) {
        final msg = chatState.messages[index];
        final isMe = msg.senderId == vm.currentUserId;
        final isDissolved = _dissolvedMessages.contains(msg.id);

        // Schedule dissolve for partner's messages after "seen"
        if (!isMe && !isDissolved) {
          _scheduleDissolve(msg.id);
        }

        if (isDissolved) {
          return const SizedBox(height: 4); // Collapsed space
        }

        return _FlashBubble(
          message: msg,
          isMe: isMe,
          isDissolving: !isMe && !isDissolved,
        );
      },
    );
  }

  Widget _buildVerdictPhase(FlashState flashState) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
              '${flashState.secondsRemaining}',
              style: GoogleFonts.outfit(
                fontSize: 72,
                fontWeight: FontWeight.w900,
                color: Colors.white.withValues(alpha: 0.15),
              ),
            )
            .animate(onPlay: (c) => c.repeat(reverse: true))
            .scale(
              begin: const Offset(1, 1),
              end: const Offset(1.1, 1.1),
              duration: 600.ms,
            ),

        const SizedBox(height: 16),

        Text(
          'MAKE YOUR CHOICE',
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Colors.white70,
            letterSpacing: 4,
          ),
        ).animate().fadeIn(duration: 600.ms),

        const SizedBox(height: 40),

        if (!_verdictSubmitted)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child:
                Row(
                      children: [
                        // KEEP button
                        Expanded(
                          child: _VerdictButton(
                            label: '⚡ KEEP',
                            color: const Color(0xFF00D68F),
                            onTap: () {
                              HapticFeedback.heavyImpact();
                              setState(() => _verdictSubmitted = true);
                              ref
                                  .read(flashViewModelProvider.notifier)
                                  .submitVerdict(true);
                            },
                          ),
                        ),
                        const SizedBox(width: 16),
                        // BURN button
                        Expanded(
                          child: _VerdictButton(
                            label: '🔥 BURN',
                            color: const Color(0xFFFF4444),
                            onTap: () {
                              HapticFeedback.heavyImpact();
                              setState(() => _verdictSubmitted = true);
                              ref
                                  .read(flashViewModelProvider.notifier)
                                  .submitVerdict(false);
                            },
                          ),
                        ),
                      ],
                    )
                    .animate()
                    .fadeIn(delay: 200.ms, duration: 600.ms)
                    .slideY(begin: 0.2, end: 0),
          )
        else
          Text(
                'Waiting for partner...',
                style: GoogleFonts.inter(
                  color: const Color(0xFFFF6B00),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              )
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .fadeIn()
              .then()
              .fadeOut(duration: 1500.ms),
      ],
    );
  }

  Widget _buildFlashInput(ChatViewModel vm, RoomModel room) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
          padding: EdgeInsets.only(
            left: 16,
            right: 8,
            top: 8,
            bottom: bottomPadding > 0 ? bottomPadding : 8,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF121218).withValues(alpha: 0.95),
            border: Border(
              top: BorderSide(
                color: const Color(0xFFFF6B00).withValues(alpha: 0.1),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: const Color(0xFFFF6B00).withValues(alpha: 0.15),
                    ),
                  ),
                  child: TextField(
                    controller: _messageController,
                    focusNode: _inputFocus,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleSend(vm, room),
                    maxLines: 2,
                    minLines: 1,
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 15),
                    decoration: InputDecoration(
                      hintText: 'Say something quick...',
                      hintStyle: GoogleFonts.inter(color: Colors.white30),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF6B00), Color(0xFFFFB800)],
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF6B00).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: IconButton(
                  onPressed: () => _handleSend(vm, room),
                  icon: const Icon(
                    Icons.send_rounded,
                    color: Colors.black,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        )
        .animate()
        .fadeIn(delay: 200.ms, duration: 400.ms)
        .slideY(begin: 0.1, end: 0);
  }

  Widget _buildResolutionOverlay() {
    final isKept = _resolutionType == 'kept';
    final isEnded = _resolutionType == 'ended';

    return AnimatedContainer(
      duration: 500.ms,
      color: Colors.black.withValues(alpha: 0.9),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
                  isKept
                      ? Icons.favorite_rounded
                      : (isEnded ? Icons.exit_to_app_rounded : Icons.local_fire_department_rounded),
                  size: 100,
                  color: isKept
                      ? const Color(0xFFFFB800)
                      : (isEnded ? Colors.white70 : const Color(0xFFFF4444)),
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
              isKept 
                  ? 'CONNECTION SAVED ✨' 
                  : (isEnded ? 'PARTNER LEFT' : 'CONNECTION LOST'),
              style: GoogleFonts.outfit(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: isKept
                    ? const Color(0xFFFFB800)
                    : (isEnded ? Colors.white : const Color(0xFFFF4444)),
                letterSpacing: 4,
                shadows: [
                  Shadow(
                    color:
                        (isKept
                                ? const Color(0xFFFFB800)
                                : (isEnded ? Colors.white24 : const Color(0xFFFF4444)))
                            .withValues(alpha: 0.6),
                    blurRadius: 20,
                  ),
                ],
              ),
            ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.2, end: 0),

            const SizedBox(height: 16),

            Text(
              isKept
                  ? 'Your connection is now permanent. Keep chatting!'
                  : (isEnded ? 'The other user has ended the chat session.' : 'The flame has gone out. Better luck next time.'),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 14, color: Colors.white54),
            ).animate().fadeIn(delay: 800.ms),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms);
  }
}

// ── Flash Timer Widget ──

class _FlashTimer extends StatelessWidget {
  const _FlashTimer({
    required this.secondsRemaining,
    required this.totalSeconds,
    this.isFlare = false,
  });
  final int secondsRemaining;
  final int totalSeconds;
  final bool isFlare;

  @override
  Widget build(BuildContext context) {
    final progress = secondsRemaining / totalSeconds;
    final color = Color.lerp(
      const Color(0xFFFF0000),
      const Color(0xFFFF6B00),
      progress,
    )!;

    final minutes = secondsRemaining ~/ 60;
    final seconds = secondsRemaining % 60;
    final timeText =
        '${minutes.toString().padLeft(1, '0')}:${seconds.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, color: color, size: 18),
              const SizedBox(width: 8),
              Text(
                timeText,
                style: GoogleFonts.outfit(
                  color: color,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              if (isFlare) ...[
                const SizedBox(width: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'FLARE ACTIVE',
                    style: GoogleFonts.outfit(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (secondsRemaining <= 10)
                Text(
                  'CHOOSE NOW',
                  style: GoogleFonts.outfit(
                    color: const Color(0xFFFF4444),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                  ),
                )
                .animate(onPlay: (c) => c.repeat(reverse: true))
                .fadeIn()
                .then()
                .fadeOut(duration: 600.ms),
            ],
          ),
          const SizedBox(height: 6),
          // Progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 3,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Flash Message Bubble ──

class _FlashBubble extends StatelessWidget {
  const _FlashBubble({
    required this.message,
    required this.isMe,
    this.isDissolving = false,
  });

  final MessageModel message;
  final bool isMe;
  final bool isDissolving;

  @override
  Widget build(BuildContext context) {
    return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            decoration: BoxDecoration(
              gradient: isMe
                  ? const LinearGradient(
                      colors: [Color(0xFFFF6B00), Color(0xFFFF8C00)],
                    )
                  : null,
              color: isMe ? null : Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(18),
              border: !isMe
                  ? Border.all(color: Colors.white.withValues(alpha: 0.05))
                  : null,
            ),
            child: Text(
              message.content,
              style: GoogleFonts.inter(
                color: isMe ? Colors.black : Colors.white,
                fontSize: 15,
                fontWeight: isMe ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ),
        )
        .animate()
        .fadeIn(duration: 200.ms)
        .slideX(begin: isMe ? 0.1 : -0.1, end: 0);
  }
}

// ── Verdict Button ──

class _VerdictButton extends StatelessWidget {
  const _VerdictButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 20),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 20),
              ],
            ),
            child: Text(
              label,
              style: GoogleFonts.outfit(
                color: color,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
              ),
            ),
          ),
        )
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .scale(
          begin: const Offset(1, 1),
          end: const Offset(1.05, 1.05),
          duration: 1200.ms,
        );
  }
}
