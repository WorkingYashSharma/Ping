import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

/// Full-screen overlay shown to the **sender** after launching a Flare.
///
/// Displays:
/// - The flare message in a glowing font
/// - A 60-second countdown ring
/// - "Broadcasting..." label with pulse
/// - Cancel button
///
/// State transitions are driven by the parent widget via [status]:
/// - `broadcasting` → countdown ring
/// - `caught` → "SOMEONE CAUGHT YOUR FLARE!" animation
/// - `expired` → "Your Flare went unanswered..." fade
class FlareBroadcastOverlay extends StatefulWidget {
  const FlareBroadcastOverlay({
    super.key,
    required this.message,
    required this.color,
    required this.secondsRemaining,
    required this.status, // 'broadcasting', 'caught', 'expired'
    this.onCancel,
  });

  final String message;
  final String color;
  final int secondsRemaining;
  final String status;
  final VoidCallback? onCancel;

  @override
  State<FlareBroadcastOverlay> createState() => _FlareBroadcastOverlayState();
}

class _FlareBroadcastOverlayState extends State<FlareBroadcastOverlay>
    with TickerProviderStateMixin {
  late AnimationController _ringController;
  bool _isShooting = true;

  @override
  void initState() {
    super.initState();
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    // Shooting animation duration
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _isShooting = false);
    });
  }

  @override
  void dispose() {
    _ringController.dispose();
    super.dispose();
  }

  Color get _flareColor {
    try {
      return Color(int.parse(widget.color));
    } catch (_) {
      return const Color(0xFFFF6B00);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isShooting && widget.status == 'broadcasting') {
      return _buildShootingAnimation();
    }

    if (widget.status == 'caught') {
      return _buildCaughtOverlay();
    }

    if (widget.status == 'expired') {
      return _buildExpiredOverlay();
    }

    return _buildBroadcastingOverlay();
  }

  Widget _buildShootingAnimation() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: const Color(0xFF050508),
      child: Stack(
        children: [
          // The Flare Streak
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  width: 4,
                  height: 100,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _flareColor,
                        _flareColor.withValues(alpha: 0),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                )
                    .animate()
                    .moveY(begin: 800, end: -1200, duration: 1.2.seconds, curve: Curves.easeInQuart)
                    .fadeOut(delay: 1.seconds, duration: 200.ms),
                
                const SizedBox(height: 100),
              ],
            ),
          ),

          // Ground glow
          Positioned(
            bottom: -50,
            left: 0,
            right: 0,
            child: Container(
              height: 200,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [_flareColor.withValues(alpha: 0.3), Colors.transparent],
                  radius: 1.0,
                ),
              ),
            ).animate().fadeOut(duration: 800.ms),
          ),
        ],
      ),
    );
  }

  Widget _buildBroadcastingOverlay() {
    final progress = widget.secondsRemaining / 60.0;

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          colors: [
            _flareColor.withValues(alpha: 0.12),
            const Color(0xFF080810),
            const Color(0xFF050508),
          ],
          center: const Alignment(0, -0.3),
          radius: 1.5,
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),

            // Countdown ring
            SizedBox(
              width: 180,
              height: 180,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Animated rings
                  for (int i = 0; i < 3; i++)
                    AnimatedBuilder(
                      animation: _ringController,
                      builder: (context, child) {
                        final ringProgress =
                            (_ringController.value + (i * 0.33)) % 1.0;
                        return Container(
                          width: 140 + (ringProgress * 60),
                          height: 140 + (ringProgress * 60),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _flareColor
                                  .withValues(alpha: 0.3 * (1 - ringProgress)),
                              width: 1.5,
                            ),
                          ),
                        );
                      },
                    ),

                  // Progress ring
                  SizedBox(
                    width: 140,
                    height: 140,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.05),
                      valueColor: AlwaysStoppedAnimation<Color>(_flareColor),
                    ),
                  ),

                  // Time display
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${widget.secondsRemaining}',
                        style: GoogleFonts.outfit(
                          fontSize: 48,
                          fontWeight: FontWeight.w900,
                          color: _flareColor,
                          shadows: [
                            Shadow(
                              color: _flareColor.withValues(alpha: 0.6),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'SEC',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _flareColor.withValues(alpha: 0.6),
                          letterSpacing: 4,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 48),

            // Message
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                '"${widget.message}"',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.4,
                  shadows: [
                    Shadow(
                      color: _flareColor.withValues(alpha: 0.3),
                      blurRadius: 10,
                    ),
                  ],
                ),
              ),
            ).animate().fadeIn(delay: 300.ms),

            const SizedBox(height: 32),

            // Broadcasting label
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _flareColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: _flareColor.withValues(alpha: 0.6),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                )
                    .animate(onPlay: (c) => c.repeat(reverse: true))
                    .scale(
                      begin: const Offset(0.8, 0.8),
                      end: const Offset(1.3, 1.3),
                      duration: 800.ms,
                    ),
                const SizedBox(width: 10),
                Text(
                  'BROADCASTING',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: _flareColor.withValues(alpha: 0.7),
                    letterSpacing: 4,
                  ),
                ),
              ],
            ).animate().fadeIn(delay: 600.ms),

            const Spacer(flex: 3),

            // Cancel button
            TextButton(
              onPressed: () {
                HapticFeedback.lightImpact();
                widget.onCancel?.call();
              },
              child: Text(
                'CANCEL',
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white30,
                  letterSpacing: 3,
                ),
              ),
            ).animate().fadeIn(delay: 1.seconds),

            const SizedBox(height: 32),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 500.ms);
  }

  Widget _buildCaughtOverlay() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Colors.black.withValues(alpha: 0.95),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Lightning bolt icon
            Icon(
              Icons.bolt_rounded,
              size: 120,
              color: _flareColor,
            )
                .animate()
                .scale(
                  begin: const Offset(0.3, 0.3),
                  end: const Offset(1.3, 1.3),
                  duration: 600.ms,
                  curve: Curves.elasticOut,
                )
                .shimmer(duration: 1.seconds, color: Colors.white),

            const SizedBox(height: 32),

            Text(
              'SOMEONE CAUGHT\nYOUR FLARE! ⚡',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: _flareColor,
                letterSpacing: 3,
                height: 1.3,
                shadows: [
                  Shadow(
                    color: _flareColor.withValues(alpha: 0.8),
                    blurRadius: 30,
                  ),
                ],
              ),
            )
                .animate()
                .fadeIn(delay: 400.ms)
                .slideY(begin: 0.2, end: 0),

            const SizedBox(height: 16),

            Text(
              'Entering Flash Chat...',
              style: GoogleFonts.inter(
                fontSize: 16,
                color: Colors.white60,
              ),
            ).animate().fadeIn(delay: 800.ms),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms);
  }

  Widget _buildExpiredOverlay() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Colors.black.withValues(alpha: 0.95),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.nights_stay_rounded,
              size: 80,
              color: Colors.white24,
            ).animate().fadeIn().scale(
                  begin: const Offset(0.8, 0.8),
                  end: const Offset(1, 1),
                  duration: 800.ms,
                ),

            const SizedBox(height: 32),

            Text(
              'YOUR FLARE\nWENT UNANSWERED',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Colors.white38,
                letterSpacing: 3,
                height: 1.3,
              ),
            ).animate().fadeIn(delay: 300.ms),

            const SizedBox(height: 16),

            Text(
              'Try a different vibe later.',
              style: GoogleFonts.inter(
                fontSize: 14,
                color: Colors.white24,
              ),
            ).animate().fadeIn(delay: 600.ms),

            const SizedBox(height: 48),

            // Back button for expired state
            GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onCancel?.call();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                ),
                child: Text(
                  'EXIT',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 4,
                  ),
                ),
              ),
            ).animate().fadeIn(delay: 1.seconds).scale(begin: const Offset(0.8, 0.8)),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 500.ms);
  }
}
