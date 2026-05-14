import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_theme.dart';

class AnonRulesScreen extends StatefulWidget {
  const AnonRulesScreen({
    super.key,
    required this.nextRoute,
    this.isFlash = false,
  });

  final String nextRoute;
  final bool isFlash;

  @override
  State<AnonRulesScreen> createState() => _AnonRulesScreenState();
}

class _AnonRulesScreenState extends State<AnonRulesScreen> {
  bool _accepted = false;

  Future<void> _handleAccept() async {
    HapticFeedback.heavyImpact();
    setState(() => _accepted = true);

    final prefs = await SharedPreferences.getInstance();
    // Using v2 keys to force show since previous version used shared keys
    final key = widget.isFlash ? 'has_seen_flash_onboarding_v2' : 'has_seen_anon_onboarding_v2';
    await prefs.setBool(key, true);

    if (mounted) {
      // Small delay for button animation
      Future.delayed(300.ms, () {
        if (mounted) {
          context.pushReplacement(widget.nextRoute);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isFlash ? 'FLASH VIBE' : 'ANONYMOUS CHAT';
    final subtitle = widget.isFlash 
        ? 'A 90-second spark. No strings attached.' 
        : 'Pure anonymity. No traces left behind.';
    final headerIcon = widget.isFlash ? Icons.bolt_rounded : Icons.visibility_off_rounded;

    return Scaffold(
      backgroundColor: const Color(0xFF080810),
      body: Stack(
        children: [
          // Ambient background elements
          Positioned(
            top: -100,
            left: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    (widget.isFlash ? const Color(0xFFFF6B00) : AppTheme.accentPink).withValues(alpha: 0.15),
                    Colors.transparent,
                  ],
                ),
              ),
            ).animate(onPlay: (c) => c.repeat(reverse: true)).scale(
                  begin: const Offset(1, 1),
                  end: const Offset(1.2, 1.2),
                  duration: 4.seconds,
                ),
          ),
          
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 40),
                
                // Header
                Center(
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                        ),
                        child: Icon(
                          headerIcon,
                          size: 40,
                          color: Colors.white,
                        ),
                      ).animate().scale(duration: 600.ms, curve: Curves.easeOutBack),
                      
                      const SizedBox(height: 24),
                      
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4,
                        ),
                      ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.2, end: 0),
                      
                      const SizedBox(height: 8),
                      
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: Colors.white60,
                          fontSize: 14,
                        ),
                      ).animate().fadeIn(delay: 400.ms),
                    ],
                  ),
                ),

                const SizedBox(height: 48),

                // Rules List
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    children: widget.isFlash ? _buildFlashRules() : _buildAnonRules(),
                  ),
                ),

                // Button
                Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: GestureDetector(
                    onTap: _handleAccept,
                    child: AnimatedContainer(
                      duration: 200.ms,
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      transform: Matrix4.diagonal3Values(
                        _accepted ? 0.95 : 1.0,
                        _accepted ? 0.95 : 1.0,
                        1.0,
                      ),
                      transformAlignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: widget.isFlash 
                            ? [const Color(0xFFFF6B00), const Color(0xFFFFB800)]
                            : [AppTheme.accentPink, const Color(0xFFFF6B00)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: (widget.isFlash ? const Color(0xFFFF6B00) : AppTheme.accentPink).withValues(alpha: 0.3),
                            blurRadius: 20,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          'I UNDERSTAND',
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                  ).animate().fadeIn(delay: 1500.ms, duration: 600.ms).slideY(begin: 0.2, end: 0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildAnonRules() {
    return [
      _buildRuleCard(
        icon: Icons.fingerprint_rounded,
        color: AppTheme.accentPink,
        title: 'Ghost Identity',
        description: 'Your profile is fully hidden. You remain a mystery behind an avatar until you decide to reveal.',
        delay: 600,
      ),
      const SizedBox(height: 16),
      _buildRuleCard(
        icon: Icons.help_outline_rounded,
        color: const Color(0xFF00D68F),
        title: 'Secret Hints',
        description: 'Ask hidden questions to test the vibe. Tap the "?" to unlock things you\'d never ask in person.',
        delay: 800,
      ),
      const SizedBox(height: 16),
      _buildRuleCard(
        icon: Icons.shield_rounded,
        color: const Color(0xFF74B9FF),
        title: 'Secure Space',
        description: 'Safe and private. We block screenshots and recordings to keep your secrets between you.',
        delay: 1000,
      ),
    ];
  }

  List<Widget> _buildFlashRules() {
    return [
      _buildRuleCard(
        icon: Icons.mood_rounded,
        color: const Color(0xFFFF6B00),
        title: 'Vibe Matching',
        description: 'Pick a mood. We match you with someone on the same wavelength instantly.',
        delay: 600,
      ),
      const SizedBox(height: 16),
      _buildRuleCard(
        icon: Icons.timer_rounded,
        color: const Color(0xFFFFB800),
        title: '90s Window',
        description: 'You have a 90-second speed chat. No pressure, just vibe and see if it clicks.',
        delay: 800,
      ),
      const SizedBox(height: 16),
      _buildRuleCard(
        icon: Icons.local_fire_department_rounded,
        color: const Color(0xFFFF4444),
        title: 'Keep or Burn',
        description: 'Tap KEEP to save the chat. If both keep, you\'ll enter an Anonymous room to continue forever!',
        delay: 1000,
      ),
    ];
  }

  Widget _buildRuleCard({
    required IconData icon,
    required Color color,
    required String title,
    required String description,
    required int delay,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  description,
                  style: GoogleFonts.inter(
                    color: Colors.white60,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ).animate().fadeIn(delay: delay.ms, duration: 500.ms).slideX(begin: 0.1, end: 0);
  }
}
