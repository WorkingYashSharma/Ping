import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'services/deep_link_service.dart';
import 'viewmodels/auth_viewmodel.dart';
import 'viewmodels/presence_viewmodel.dart';
import 'widgets/chat/invite_notification_wrapper.dart';

/// Root application widget.
///
/// Owns the [GoRouter] and [ThemeData]. Everything below this
/// is driven by routing and Riverpod providers.
class PingApp extends ConsumerStatefulWidget {
  const PingApp({super.key});

  @override
  ConsumerState<PingApp> createState() => _PingAppState();
}

class _PingAppState extends ConsumerState<PingApp> with WidgetsBindingObserver {
  late final _router = createRouter();
  bool _isObscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Start deep link listener once at boot.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(deepLinkServiceProvider).start((roomId) {
        if (mounted && ref.read(authViewModelProvider).isAuthenticated) {
          _router.push(AppRoutes.chatPath(roomId));
        }
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ref.read(deepLinkServiceProvider).stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (!_isObscured) setState(() => _isObscured = true);
    } else if (state == AppLifecycleState.resumed) {
      if (_isObscured) setState(() => _isObscured = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(appThemeProvider);

    // Start/stop presence based on auth state.
    ref.listen(authViewModelProvider, (prev, next) {
      final wasAuth = prev?.isAuthenticated ?? false;
      final isAuth = next.isAuthenticated;

      if (isAuth && !wasAuth) {
        ref.read(presenceViewModelProvider.notifier).start();
      } else if (!isAuth && wasAuth) {
        ref.read(presenceViewModelProvider.notifier).stop();
      }
    });

    return MaterialApp.router(
      title: 'Ping',
      debugShowCheckedModeBanner: false,
      theme: switch (themeMode) {
        AppThemeMode.anonymous => AppTheme.anonymousTheme,
        AppThemeMode.flash => AppTheme.flashTheme,
        AppThemeMode.normal => AppTheme.darkTheme,
      },
      routerConfig: _router,
      builder: (context, child) {
        return Stack(
          children: [
            InviteNotificationWrapper(
              onAccept: (roomId) {
                _router.push(AppRoutes.chatPath(roomId));
              },
              child: child!,
            ),
            if (_isObscured)
              Container(
                color: Colors.black,
                child: const Center(
                  child: Icon(
                    Icons.security,
                    color: Colors.white24,
                    size: 80,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
