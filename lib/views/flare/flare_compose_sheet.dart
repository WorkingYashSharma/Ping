import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

/// Full-screen modal overlay for composing and launching a Flare.
///
/// Features:
/// - Large centered text field with live word counter (max 10)
/// - 5 preset "Flare Colors" with glow selection
/// - Pulsing "LAUNCH" button
/// - Cooldown display if user fired recently
class FlareComposeSheet extends StatefulWidget {
  const FlareComposeSheet({
    super.key,
    required this.onLaunch,
    this.canFire = true,
    this.cooldownRemaining = 0,
  });

  final void Function(String message, String color) onLaunch;
  final bool canFire;
  final int cooldownRemaining;

  @override
  State<FlareComposeSheet> createState() => _FlareComposeSheetState();
}

class _FlareComposeSheetState extends State<FlareComposeSheet> {
  final _controller = TextEditingController();
  String _selectedColor = '0xFFFF6B00'; // Default: Neon Orange
  int _wordCount = 0;

  static const _flareColors = [
    {'name': 'Neon Orange', 'hex': '0xFFFF6B00', 'color': Color(0xFFFF6B00)},
    {'name': 'Cyber Blue', 'hex': '0xFF00D4FF', 'color': Color(0xFF00D4FF)},
    {'name': 'Toxic Green', 'hex': '0xFF00FF9D', 'color': Color(0xFF00FF9D)},
    {'name': 'Hot Pink', 'hex': '0xFFFF006E', 'color': Color(0xFFFF006E)},
    {'name': 'Electric Purple', 'hex': '0xFFA29BFE', 'color': Color(0xFFA29BFE)},
  ];

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateWordCount);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _updateWordCount() {
    final text = _controller.text.trim();
    setState(() {
      _wordCount = text.isEmpty ? 0 : text.split(RegExp(r'\s+')).length;
    });
  }

  Color get _activeColor {
    final match = _flareColors.firstWhere(
      (c) => c['hex'] == _selectedColor,
      orElse: () => _flareColors.first,
    );
    return match['color'] as Color;
  }

  bool get _canLaunch =>
      widget.canFire && _wordCount > 0 && _wordCount <= 10;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [
              _activeColor.withValues(alpha: 0.15),
              const Color(0xFF080810),
              const Color(0xFF050508),
            ],
            center: const Alignment(0, -0.2),
            radius: 1.5,
            stops: const [0.0, 0.6, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top bar with close
              _buildTopBar(),

              const Spacer(flex: 1),

              // Title
              _buildTitle(),

              const SizedBox(height: 40),

              // Text input
              _buildTextInput(),

              const SizedBox(height: 24),

              // Word counter
              _buildWordCounter(),

              const SizedBox(height: 40),

              // Color picker
              _buildColorPicker(),

              const Spacer(flex: 2),

              // Launch button or cooldown
              if (widget.canFire)
                _buildLaunchButton()
              else
                _buildCooldownDisplay(),

              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white54),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.05),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms);
  }

  Widget _buildTitle() {
    return Column(
      children: [
        // Flare icon
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_activeColor, _activeColor.withValues(alpha: 0.6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: _activeColor.withValues(alpha: 0.5),
                blurRadius: 30,
                spreadRadius: 5,
              ),
            ],
          ),
          child: const Center(
            child: Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 28),
          ),
        )
            .animate()
            .scale(
              begin: const Offset(0.5, 0.5),
              end: const Offset(1, 1),
              duration: 600.ms,
              curve: Curves.elasticOut,
            )
            .shimmer(duration: 2.seconds, color: Colors.white54),

        const SizedBox(height: 20),

        Text(
          'FIRE A FLARE',
          style: GoogleFonts.outfit(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: _activeColor,
            letterSpacing: 6,
            shadows: [
              Shadow(
                color: _activeColor.withValues(alpha: 0.5),
                blurRadius: 20,
              ),
            ],
          ),
        ).animate().fadeIn(delay: 200.ms, duration: 500.ms),

        const SizedBox(height: 8),

        Text(
          '10 words. 60 seconds. One connection.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: Colors.white54,
            letterSpacing: 0.5,
          ),
        ).animate().fadeIn(delay: 400.ms, duration: 500.ms),
      ],
    );
  }

  Widget _buildTextInput() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: AnimatedContainer(
        duration: 300.ms,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _activeColor.withValues(alpha: _wordCount > 10 ? 0.8 : 0.2),
            width: _wordCount > 10 ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: _activeColor.withValues(alpha: 0.1),
              blurRadius: 20,
            ),
          ],
        ),
        child: TextField(
          controller: _controller,
          maxLines: 3,
          minLines: 2,
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
          decoration: InputDecoration(
            hintText: 'What\'s on your mind?',
            hintStyle: GoogleFonts.outfit(
              color: Colors.white24,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.all(24),
          ),
        ),
      ),
    ).animate().fadeIn(delay: 500.ms, duration: 500.ms).slideY(begin: 0.1, end: 0);
  }

  Widget _buildWordCounter() {
    final isOver = _wordCount > 10;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedContainer(
          duration: 200.ms,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: isOver
                ? const Color(0xFFFF4444).withValues(alpha: 0.15)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isOver
                  ? const Color(0xFFFF4444).withValues(alpha: 0.5)
                  : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: Text(
            '$_wordCount / 10 words',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isOver ? const Color(0xFFFF4444) : Colors.white54,
            ),
          ),
        ),
      ],
    ).animate().fadeIn(delay: 600.ms);
  }

  Widget _buildColorPicker() {
    return Column(
      children: [
        Text(
          'FLARE COLOR',
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white30,
            letterSpacing: 3,
          ),
        ).animate().fadeIn(delay: 700.ms),

        const SizedBox(height: 16),

        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: _flareColors.asMap().entries.map((entry) {
            final idx = entry.key;
            final colorData = entry.value;
            final hex = colorData['hex'] as String;
            final color = colorData['color'] as Color;
            final isSelected = _selectedColor == hex;

            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedColor = hex);
              },
              child: AnimatedContainer(
                duration: 200.ms,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: isSelected ? 44 : 36,
                height: isSelected ? 44 : 36,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? Colors.white : Colors.transparent,
                    width: isSelected ? 3 : 0,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.6),
                            blurRadius: 16,
                            spreadRadius: 2,
                          ),
                        ]
                      : [],
                ),
              ),
            )
                .animate()
                .fadeIn(
                  delay: Duration(milliseconds: 800 + (idx * 80)),
                  duration: 300.ms,
                )
                .scale(
                  begin: const Offset(0.5, 0.5),
                  end: const Offset(1, 1),
                );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildLaunchButton() {
    return GestureDetector(
      onTap: _canLaunch
          ? () {
              HapticFeedback.heavyImpact();
              widget.onLaunch(_controller.text.trim(), _selectedColor);
            }
          : null,
      child: AnimatedOpacity(
        duration: 200.ms,
        opacity: _canLaunch ? 1.0 : 0.4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_activeColor, _activeColor.withValues(alpha: 0.7)],
            ),
            borderRadius: BorderRadius.circular(32),
            boxShadow: _canLaunch
                ? [
                    BoxShadow(
                      color: _activeColor.withValues(alpha: 0.4),
                      blurRadius: 24,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : [],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 22),
              const SizedBox(width: 10),
              Text(
                'LAUNCH',
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 4,
                ),
              ),
            ],
          ),
        ),
      ),
    )
        .animate()
        .fadeIn(delay: 1.seconds, duration: 500.ms)
        .then()
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .scale(
          begin: const Offset(1, 1),
          end: const Offset(1.04, 1.04),
          duration: 1500.ms,
        );
  }

  Widget _buildCooldownDisplay() {
    final minutes = widget.cooldownRemaining ~/ 60;
    final seconds = widget.cooldownRemaining % 60;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.timer_rounded,
                color: Colors.white38,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'COOLDOWN: ${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white38,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'You can fire again soon...',
          style: GoogleFonts.inter(
            fontSize: 12,
            color: Colors.white24,
          ),
        ),
      ],
    ).animate().fadeIn(delay: 800.ms);
  }
}
