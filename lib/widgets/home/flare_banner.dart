import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/flare_model.dart';

/// A pulsating banner shown on the Home Screen when an active Flare
/// is broadcast by another user.
///
/// Displays the 10-word message in the sender's chosen color,
/// a "CATCH ⚡" button, and auto-dismisses when the flare expires.
class FlareBanner extends StatelessWidget {
  const FlareBanner({
    super.key,
    required this.flare,
    required this.onCatch,
    required this.onDismiss,
    this.isCatching = false,
  });

  final FlareModel flare;
  final VoidCallback onCatch;
  final VoidCallback onDismiss;
  final bool isCatching;

  Color get _flareColor {
    try {
      return Color(int.parse(flare.color));
    } catch (_) {
      return const Color(0xFFFF6B00);
    }
  }

  @override
  Widget build(BuildContext context) {
    final secondsLeft = flare.secondsRemaining;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _flareColor.withValues(alpha: 0.15),
            const Color(0xFF0D0D1A),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _flareColor.withValues(alpha: 0.4),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _flareColor.withValues(alpha: 0.2),
            blurRadius: 24,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Subtle progress bar at bottom
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: secondsLeft / 60.0,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation<Color>(
                  _flareColor.withValues(alpha: 0.2),
                ),
                minHeight: 3,
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top row: icon + "FLARE" label + dismiss
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: _flareColor.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Icon(
                            Icons.rocket_launch_rounded,
                            color: _flareColor,
                            size: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'FLARE',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: _flareColor,
                          letterSpacing: 3,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _flareColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${secondsLeft}s',
                          style: GoogleFonts.outfit(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: _flareColor.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: onDismiss,
                        child: Icon(
                          Icons.close_rounded,
                          color: Colors.white24,
                          size: 18,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Message + Catch button
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          flare.message,
                          style: GoogleFonts.outfit(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.3,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                      GestureDetector(
                        onTap: isCatching
                            ? null
                            : () {
                                HapticFeedback.heavyImpact();
                                onCatch();
                              },
                        child: AnimatedContainer(
                          duration: 200.ms,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                _flareColor,
                                _flareColor.withValues(alpha: 0.7),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: _flareColor.withValues(alpha: 0.4),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: isCatching
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                            Colors.white),
                                  ),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.bolt_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'CATCH',
                                      style: GoogleFonts.outfit(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      )
                          .animate(onPlay: (c) => c.repeat(reverse: true))
                          .scale(
                            begin: const Offset(1, 1),
                            end: const Offset(1.05, 1.05),
                            duration: 1200.ms,
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    )
        .animate()
        .fadeIn(duration: 400.ms)
        .slideY(begin: -0.3, end: 0, curve: Curves.easeOutCubic)
        .shimmer(
          delay: 500.ms,
          duration: 2.seconds,
          color: _flareColor.withValues(alpha: 0.1),
        );
  }
}
