import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/room_model.dart';
import '../../../viewmodels/presence_viewmodel.dart';
import '../../../repositories/room_repository.dart';

class StandoffOverlay extends ConsumerStatefulWidget {
  const StandoffOverlay({
    super.key,
    required this.room,
    required this.currentUserId,
    required this.onComplete,
    required this.onDecline,
  });

  final RoomModel room;
  final String currentUserId;
  final VoidCallback onComplete;
  final Function(String?) onDecline;

  @override
  ConsumerState<StandoffOverlay> createState() => _StandoffOverlayState();
}

class _StandoffOverlayState extends ConsumerState<StandoffOverlay>
    with TickerProviderStateMixin {
  late StreamSubscription _standoffSub;
  Map<String, dynamic> _standoffData = {};
  bool _isHolding = false;
  double _localProgress = 0.0;
  Timer? _progressTimer;
  
  late AnimationController _pulseController;
  late AnimationController _shatterController;

  @override
  void initState() {
    super.initState();
    _standoffSub = ref.read(roomRepositoryProvider).watchStandoff(widget.room.id).listen((data) {
      if (!mounted) return;
      setState(() => _standoffData = data);
      
      final status = data['status'] as String?;
      if (status == 'completed') {
        _triggerShatterAndReveal();
      } else if (status == 'declined') {
        widget.onDecline(data['resolved_by'] as String?);
      }
    });

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _shatterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _startProgressLogic();
  }

  @override
  void dispose() {
    _standoffSub.cancel();
    _progressTimer?.cancel();
    _pulseController.dispose();
    _shatterController.dispose();
    super.dispose();
  }

  void _startProgressLogic() {
    _progressTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted) return;

      final holding = Map<String, dynamic>.from(_standoffData['holding'] ?? {});
      final partnerId = widget.room.otherUserId;
      final bothHolding = _isHolding && holding[partnerId] == true;

      if (bothHolding) {
        _localProgress += 0.015; // ~3.3 seconds to 100%
        if (_localProgress >= 1.0) {
          _localProgress = 1.0;
          _handleCompletion();
        }
        _triggerHaptics();
      } else {
        // Drop progress if not both holding
        _localProgress -= 0.01;
        if (_localProgress < 0) _localProgress = 0;
      }

      if (bothHolding || _localProgress > 0) {
        setState(() {});
        // Only initiator updates the shared progress to avoid conflict, 
        // or we just rely on local progress for UI and sync completion.
        if (_standoffData['initiator_id'] == widget.currentUserId) {
           ref.read(presenceServiceProvider).updateStandoffProgress(widget.room.id, _localProgress);
        }
      }
    });
  }

  void _triggerHaptics() {
    if (_localProgress > 0.95) {
      HapticFeedback.vibrate();
    } else if (_localProgress > 0.8) {
      HapticFeedback.heavyImpact();
    } else if (_localProgress > 0.5) {
      HapticFeedback.mediumImpact();
    } else if (_localProgress > 0.1) {
      HapticFeedback.lightImpact();
    }
  }

  void _handleCompletion() {
    if (_standoffData['status'] == 'completed') return;
    ref.read(presenceServiceProvider).resolveStandoff(widget.room.id, 'completed');
  }

  void _triggerShatterAndReveal() {
    _shatterController.forward().then((_) {
      widget.onComplete();
    });
  }

  @override
  Widget build(BuildContext context) {
    final holding = Map<String, dynamic>.from(_standoffData['holding'] ?? {});
    final partnerId = widget.room.otherUserId;
    final partnerHolding = holding[partnerId] == true;
    final initiatorId = _standoffData['initiator_id'] as String?;
    final isInitiator = initiatorId == widget.currentUserId;

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Glassmorphic Backdrop
          BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              color: Colors.black.withValues(alpha: 0.8),
            ),
          ),

          // Main Content
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 40),
                Text(
                  'IDENTITY STAND-OFF',
                  style: GoogleFonts.outfit(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 4,
                    shadows: [
                      Shadow(
                        color: AppTheme.accentViolet.withValues(alpha: 0.5),
                        blurRadius: 20,
                      ),
                    ],
                  ),
                ).animate().fadeIn().slideY(begin: -0.2, end: 0),
                
                const SizedBox(height: 8),
                Text(
                  'BOTH MUST HOLD TO REVEAL',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white54,
                    letterSpacing: 2,
                  ),
                ).animate().fadeIn(delay: 200.ms),

                const Spacer(),

                // The Visual Center (Avatars + Progress + Electricity)
                _buildStandoffCore(partnerHolding),

                const Spacer(),

                // The Hold Button
                _buildHoldButton(),

                const SizedBox(height: 24),

                // Actions
                if (!isInitiator && _standoffData['status'] == 'pending')
                  TextButton(
                    onPressed: () => ref.read(presenceServiceProvider).resolveStandoff(widget.room.id, 'declined', resolvedBy: widget.currentUserId),
                    child: Text(
                      'DECLINE REQUEST',
                      style: GoogleFonts.outfit(
                        color: Colors.redAccent,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ).animate().fadeIn(delay: 600.ms)
                else
                  TextButton(
                    onPressed: () => ref.read(presenceServiceProvider).resolveStandoff(widget.room.id, 'cancelled', resolvedBy: widget.currentUserId),
                    child: Text(
                      'CANCEL',
                      style: GoogleFonts.outfit(
                        color: Colors.white38,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ).animate().fadeIn(delay: 600.ms),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandoffCore(bool partnerHolding) {
    return SizedBox(
      height: 300,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Progress Ring
          SizedBox(
            width: 220,
            height: 220,
            child: CircularProgressIndicator(
              value: _localProgress,
              strokeWidth: 8,
              color: AppTheme.accentViolet,
              backgroundColor: Colors.white10,
            ),
          ),

          // Glow effect for ring
          if (_isHolding && partnerHolding)
            Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.accentViolet.withValues(alpha: 0.3 * _localProgress),
                    blurRadius: 30,
                    spreadRadius: 10,
                  ),
                ],
              ),
            ),

          // Avatars
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildAvatar(true), // Me
              const SizedBox(width: 80),
              _buildAvatar(false, partnerHolding), // Partner
            ],
          ),

          // Electricity / Connection lines
          if (_isHolding && partnerHolding)
             CustomPaint(
               size: const Size(100, 50),
               painter: _ElectricityPainter(progress: _localProgress),
             ),
        ],
      ),
    );
  }

  Widget _buildAvatar(bool isMe, [bool isPartnerHolding = false]) {
    final bool holding = isMe ? _isHolding : isPartnerHolding;
    
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedScale(
          scale: holding ? 1.1 : 1.0,
          duration: const Duration(milliseconds: 200),
          child: Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: holding ? AppTheme.accentViolet : Colors.white24,
                width: 3,
              ),
              boxShadow: holding ? [
                BoxShadow(
                  color: AppTheme.accentViolet.withValues(alpha: 0.5),
                  blurRadius: 15,
                )
              ] : [],
            ),
            child: ClipOval(
              child: Image.asset(
                'assets/images/anon_mask.png', // Fallback or placeholder
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: Colors.white10,
                  child: const Icon(Icons.face_retouching_off_rounded, color: Colors.white, size: 30),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          isMe ? 'YOU' : widget.room.label.toUpperCase(),
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: holding ? AppTheme.accentViolet : Colors.white38,
            letterSpacing: 2,
          ),
        ),
        if (holding)
          Text(
            'HOLDING',
            style: GoogleFonts.inter(
              fontSize: 8,
              fontWeight: FontWeight.w900,
              color: AppTheme.accentViolet,
            ),
          ).animate(onPlay: (c) => c.repeat()).fadeIn().fadeOut(delay: 500.ms),
      ],
    );
  }

  Widget _buildHoldButton() {
    return GestureDetector(
      onLongPressStart: (_) {
        setState(() => _isHolding = true);
        ref.read(presenceServiceProvider).updateStandoffHolding(widget.room.id, true);
        HapticFeedback.mediumImpact();
      },
      onLongPressEnd: (_) {
        setState(() => _isHolding = false);
        ref.read(presenceServiceProvider).updateStandoffHolding(widget.room.id, false);
      },
      child: AnimatedScale(
        scale: _isHolding ? 0.9 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: _isHolding 
                ? [AppTheme.accentViolet, AppTheme.accentViolet.withValues(alpha: 0.7)]
                : [Colors.white12, Colors.white24],
            ),
            boxShadow: _isHolding ? [
              BoxShadow(
                color: AppTheme.accentViolet.withValues(alpha: 0.4),
                blurRadius: 20,
                spreadRadius: 5,
              )
            ] : [],
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.fingerprint_rounded, color: Colors.white, size: 40),
                const SizedBox(height: 4),
                Text(
                  _isHolding ? 'HOLDING' : 'HOLD',
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ElectricityPainter extends CustomPainter {
  _ElectricityPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.accentViolet.withValues(alpha: 0.6)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(-40, 25);
    
    // Create a zigzag/electric line
    for (var i = 1; i <= 5; i++) {
      final x = -40.0 + (i * 36.0);
      final y = 25.0 + (i % 2 == 0 ? 10.0 : -10.0);
      path.lineTo(x, y);
    }
    path.lineTo(140, 25);

    canvas.drawPath(path, paint);
    
    // Draw secondary glowing path
    paint.strokeWidth = 1;
    paint.color = Colors.white70;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
