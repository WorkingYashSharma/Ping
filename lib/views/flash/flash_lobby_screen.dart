import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../viewmodels/flash_viewmodel.dart';
import '../../widgets/common/app_dialog.dart';

class FlashLobbyScreen extends ConsumerStatefulWidget {
  const FlashLobbyScreen({super.key});

  @override
  ConsumerState<FlashLobbyScreen> createState() => _FlashLobbyScreenState();
}

class _FlashLobbyScreenState extends ConsumerState<FlashLobbyScreen> {
  String? _selectedMood;

  static const _moods = [
    {'name': 'Chill', 'icon': Icons.ac_unit_rounded, 'color': Color(0xFF74B9FF)},
    {'name': 'Fire', 'icon': Icons.local_fire_department_rounded, 'color': Color(0xFFFF6B6B)},
    {'name': 'Zen', 'icon': Icons.spa_rounded, 'color': Color(0xFF00D68F)},
    {'name': 'Hype', 'icon': Icons.bolt_rounded, 'color': Color(0xFFFF6B00)},
    {'name': 'Mysterious', 'icon': Icons.nights_stay_rounded, 'color': Color(0xFFA29BFE)},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appThemeProvider.notifier).state = AppThemeMode.flash;
    });
  }

  @override
  Widget build(BuildContext context) {
    final flashState = ref.watch(flashViewModelProvider);

    ref.listen(flashViewModelProvider, (prev, next) {
      if (next.status == FlashStatus.matched && next.roomId != null) {
        // Capture router before async gap
        final router = GoRouter.of(context);
        Future.delayed(const Duration(milliseconds: 1200), () {
          if (mounted) {
            router.pushReplacement(AppRoutes.flashChatPath(next.roomId!));
          }
        });
      }
      if (next.status == FlashStatus.error && next.error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.error!)),
        );
        _handleExit();
      }
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final confirmed = await AppDialog.show(
          context,
          title: 'Cancel Flash?',
          content: 'Are you sure you want to leave?',
          confirmText: 'Leave',
          isDestructive: true,
        );
        if (confirmed == true && context.mounted) {
          _handleExit();
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            // Background
            Container(
              width: double.infinity,
              height: double.infinity,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFFF6B00).withValues(alpha: 0.2),
                    const Color(0xFF080810),
                  ],
                  center: const Alignment(0, -0.3),
                  radius: 1.4,
                ),
              ),
            ),

            // Scanlines
            Positioned.fill(
              child: CustomPaint(
                painter: _ScanlinePainter(
                  color: const Color(0xFFFF6B00).withValues(alpha: 0.02),
                ),
              ),
            ),

            // Content
            SafeArea(
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    const Spacer(),

                    // Lightning icon
                    if (flashState.status == FlashStatus.idle)
                      _buildMoodSelector()
                  else if (flashState.status == FlashStatus.searching)
                    _buildSearchingUI()
                  else if (flashState.status == FlashStatus.matched)
                    _buildMatchedUI(),

                  const Spacer(),

                  // Cancel Button
                  if (flashState.status != FlashStatus.matched)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 48),
                      child: OutlinedButton(
                        onPressed: () async {
                          final confirmed = await AppDialog.show(
                            context,
                            title: 'Cancel Flash?',
                            content: 'Are you sure you want to leave?',
                            confirmText: 'Leave',
                            isDestructive: true,
                          );
                          if (confirmed == true) _handleExit();
                        },
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                            color: const Color(0xFFFF6B00).withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 32),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          flashState.status == FlashStatus.idle ? 'GO BACK' : 'CANCEL',
                          style: GoogleFonts.outfit(
                            color: const Color(0xFFFF6B00),
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            letterSpacing: 3,
                          ),
                        ),
                      ),
                    ).animate().fadeIn(delay: 800.ms),

                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),

            // Back button
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 16,
              child: IconButton(
                onPressed: () async {
                  final confirmed = await AppDialog.show(
                    context,
                    title: 'Cancel Flash?',
                    content: 'Are you sure you want to leave?',
                    confirmText: 'Leave',
                    isDestructive: true,
                  );
                  if (confirmed == true) _handleExit();
                },
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white70),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.05),
                ),
              ).animate().fadeIn(delay: 300.ms).slideX(begin: -0.2, end: 0),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoodSelector() {
    return Column(
      children: [
        // Lightning Icon
        _FlashPulseIcon(),
        const SizedBox(height: 48),

        Text(
          'FLASH VIBE',
          style: GoogleFonts.outfit(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: const Color(0xFFFF6B00),
            letterSpacing: 6,
            shadows: [
              Shadow(
                color: const Color(0xFFFF6B00).withValues(alpha: 0.5),
                blurRadius: 20,
              ),
            ],
          ),
        ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.2, end: 0),

        const SizedBox(height: 8),

        Text(
          '90 seconds. One chance.',
          style: GoogleFonts.inter(
            fontSize: 14,
            color: Colors.white60,
            letterSpacing: 1,
          ),
        ).animate().fadeIn(delay: 300.ms, duration: 600.ms),

        const SizedBox(height: 40),

        Text(
          'SET YOUR VIBE',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Colors.white38,
            letterSpacing: 4,
          ),
        ).animate().fadeIn(delay: 500.ms),

        const SizedBox(height: 16),

        // Mood Chips
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: _moods.asMap().entries.map((entry) {
            final idx = entry.key;
            final mood = entry.value;
            final name = mood['name'] as String;
            final icon = mood['icon'] as IconData;
            final color = mood['color'] as Color;
            final isSelected = _selectedMood == name;

            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedMood = name);
              },
              child: AnimatedContainer(
                duration: 200.ms,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? color.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isSelected ? color : Colors.white.withValues(alpha: 0.1),
                    width: isSelected ? 2 : 1,
                  ),
                  boxShadow: isSelected
                      ? [BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 16)]
                      : [],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18, color: isSelected ? color : Colors.white70),
                    const SizedBox(width: 8),
                    Text(
                      name,
                      style: GoogleFonts.outfit(
                        color: isSelected ? color : Colors.white70,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ).animate().fadeIn(
              delay: Duration(milliseconds: 600 + (idx * 100)),
              duration: 400.ms,
            ).slideY(begin: 0.2, end: 0);
          }).toList(),
        ),

        const SizedBox(height: 40),

        // GO Button
        if (_selectedMood != null)
          GestureDetector(
            onTap: () {
              HapticFeedback.heavyImpact();
              ref.read(flashViewModelProvider.notifier).enterLobby(_selectedMood!);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF6B00), Color(0xFFFFB800)],
                ),
                borderRadius: BorderRadius.circular(32),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF6B00).withValues(alpha: 0.4),
                    blurRadius: 24,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 2.0), // Optical centering
                    child: Icon(Icons.bolt_rounded, color: Colors.black, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'FLASH',
                    style: GoogleFonts.outfit(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                      letterSpacing: 3,
                    ),
                  ),
                ],
              ),
            ),
          )
              .animate()
              .fadeIn(duration: 400.ms)
              .scale(begin: const Offset(0.8, 0.8), end: const Offset(1, 1))
              .then()
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scale(
                begin: const Offset(1, 1),
                end: const Offset(1.05, 1.05),
                duration: 1500.ms,
              ),
      ],
    );
  }

  Widget _buildSearchingUI() {
    return Column(
      children: [
        _FlashPulseIcon(),
        const SizedBox(height: 48),
        Text(
          'FINDING A MATCH',
          style: GoogleFonts.outfit(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: const Color(0xFFFF6B00),
            letterSpacing: 6,
            shadows: [
              Shadow(
                color: const Color(0xFFFF6B00).withValues(alpha: 0.5),
                blurRadius: 10,
              ),
            ],
          ),
        ).animate(onPlay: (c) => c.repeat(reverse: true))
         .custom(
           duration: 1.5.seconds,
           builder: (context, value, child) => Opacity(
             opacity: 0.7 + (value * 0.3),
             child: child,
           ),
         ),
        const SizedBox(height: 16),
        Text(
          'Searching for someone in the ${_selectedMood ?? 'any'} vibe...',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 14,
            color: Colors.white54,
            letterSpacing: 0.5,
          ),
        ).animate().fadeIn(delay: 500.ms),
      ],
    );
  }

  Widget _buildMatchedUI() {
    return Column(
      children: [
        // Lightning crack effect
        Icon(
          Icons.bolt_rounded,
          size: 120,
          color: const Color(0xFFFFB800),
        )
            .animate()
            .scale(
              begin: const Offset(0.3, 0.3),
              end: const Offset(1.2, 1.2),
              duration: 400.ms,
              curve: Curves.elasticOut,
            )
            .shimmer(duration: 600.ms, color: Colors.white),

        const SizedBox(height: 32),

        Text(
          'MATCHED!',
          style: GoogleFonts.outfit(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            color: const Color(0xFFFFB800),
            letterSpacing: 6,
            shadows: [
              Shadow(
                color: const Color(0xFFFFB800).withValues(alpha: 0.8),
                blurRadius: 30,
              ),
            ],
          ),
        ).animate().fadeIn(delay: 300.ms).scale(
          begin: const Offset(0.5, 0.5),
          end: const Offset(1, 1),
          curve: Curves.elasticOut,
        ),

        const SizedBox(height: 16),

        Text(
          'Get ready...',
          style: GoogleFonts.inter(fontSize: 16, color: Colors.white70),
        ).animate().fadeIn(delay: 600.ms),
      ],
    );
  }

  void _handleExit() {
    ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
    ref.read(flashViewModelProvider.notifier).leaveLobby();
    if (mounted) context.pop();
  }
}

// ── Flash Pulse Icon ──

class _FlashPulseIcon extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Outer rings
        for (int i = 0; i < 3; i++)
          Container(
            width: 120 + (i * 40),
            height: 120 + (i * 40),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFFFF6B00).withValues(alpha: 0.2),
                width: 1.5,
              ),
            ),
          ).animate(onPlay: (c) => c.repeat(reverse: true))
           .scale(
             begin: const Offset(0.85, 0.85),
             end: const Offset(1.15, 1.15),
             duration: (1500 + (i * 500)).ms,
             curve: Curves.easeInOut,
           ),

        // Shadow container to prevent shimmer from making a square box
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFF6B00).withValues(alpha: 0.6),
                blurRadius: 40,
                spreadRadius: 10,
              ),
            ],
          ),
        ),

        // Core
        Container(
          width: 80,
          height: 80,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFFFF6B00), Color(0xFFFFB800)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            shape: BoxShape.circle,
          ),
          child: const Center(
            child: Padding(
              padding: EdgeInsets.only(left: 4.0), // Optical alignment shift
              child: Icon(
                Icons.bolt_rounded,
                color: Colors.black,
                size: 44,
              ),
            ),
          ),
        ).animate(onPlay: (c) => c.repeat())
         .shimmer(duration: 2.seconds, color: Colors.white70),
      ],
    );
  }
}

// ── Scanline Painter ──

class _ScanlinePainter extends CustomPainter {
  final Color color;
  _ScanlinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;

    for (double i = 0; i < size.height; i += 4) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
