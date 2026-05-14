import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../viewmodels/anonymous_viewmodel.dart';
import '../../widgets/common/app_dialog.dart';

class AnonymousLobbyScreen extends ConsumerStatefulWidget {
  const AnonymousLobbyScreen({super.key});

  @override
  ConsumerState<AnonymousLobbyScreen> createState() => _AnonymousLobbyScreenState();
}

class _AnonymousLobbyScreenState extends ConsumerState<AnonymousLobbyScreen> {
  @override
  void initState() {
    super.initState();
    // Set theme to anonymous immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appThemeProvider.notifier).state = AppThemeMode.anonymous;
      ref.read(anonymousViewModelProvider.notifier).enterLobby();
    });
  }

  @override
  Widget build(BuildContext context) {

    ref.listen(anonymousViewModelProvider, (prev, next) {
      if (next.status == LobbyStatus.matched && next.roomId != null) {
        context.pushReplacement(AppRoutes.chatPath(next.roomId!));
      }
      if (next.status == LobbyStatus.error && next.error != null) {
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
          title: 'Cancel Search?',
          content: 'Are you sure you want to leave the lobby?',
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
            Container(
              width: double.infinity,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
                      Colors.black,
                    ],
                    center: const Alignment(0, -0.3),
                    radius: 1.4,
                  ),
                ),
                child: Stack(
                  children: [
                    // Subtle background scanlines
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ScanlinePainter(
                          color: Theme.of(context).primaryColor.withValues(alpha: 0.03),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                  // Animated Pulse Icon
                  _PulseIcon(),
                  
                  const SizedBox(height: 48),

                  // Status Text
                  Text(
                    'FINDING SOMEONE',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      letterSpacing: 6,
                      fontWeight: FontWeight.w900,
                      color: Theme.of(context).colorScheme.primary,
                      shadows: [
                        Shadow(
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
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
                    'Hang tight, we\'re matching you with a mystery partner.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Colors.white,
                      letterSpacing: 0.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ).animate().fadeIn(delay: 500.ms, duration: 800.ms).slideY(begin: 0.2, end: 0),

                  const SizedBox(height: 64),

                  // Cancel Button
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 48),
                    child: OutlinedButton(
                      onPressed: () async {
                         final confirmed = await AppDialog.show(
                          context,
                          title: 'Cancel Search?',
                          content: 'Are you sure you want to leave the lobby?',
                          confirmText: 'Leave',
                          isDestructive: true,
                        );
                        if (confirmed == true) {
                          _handleExit();
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'CANCEL SEARCH',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          letterSpacing: 3,
                        ),
                      ),
                    ),
                  ).animate().fadeIn(delay: 1200.ms),
                      ],
                    ),
                  ],
                ),
              ),

            // Top Back Button
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 16,
              child: IconButton(
                onPressed: () async {
                  final confirmed = await AppDialog.show(
                    context,
                    title: 'Cancel Search?',
                    content: 'Are you sure you want to leave the lobby?',
                    confirmText: 'Leave',
                    isDestructive: true,
                  );
                  if (confirmed == true) {
                    _handleExit();
                  }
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

  void _handleExit() {
    ref.read(appThemeProvider.notifier).state = AppThemeMode.normal;
    ref.read(anonymousViewModelProvider.notifier).leaveLobby();
    context.pop();
  }
}

class _PulseIcon extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Outer Rings
        for (int i = 0; i < 3; i++)
          Container(
            width: 120 + (i * 40),
            height: 120 + (i * 40),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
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

        // Core Icon
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                blurRadius: 40,
                spreadRadius: 10,
              ),
            ],
          ),
          child: const Icon(
            Icons.fingerprint_rounded,
            color: Colors.black,
            size: 44,
          ),
        ).animate(onPlay: (c) => c.repeat())
         .shimmer(duration: 2.seconds, color: Colors.white70),
      ],
    );
  }
}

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
