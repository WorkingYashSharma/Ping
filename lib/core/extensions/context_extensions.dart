import 'package:flutter/material.dart';
import '../utils/app_notifications.dart';

/// Convenience extensions on [BuildContext] for cleaner widget code.
extension ContextX on BuildContext {
  ThemeData get theme => Theme.of(this);
  TextTheme get textTheme => theme.textTheme;
  ColorScheme get colorScheme => theme.colorScheme;
  MediaQueryData get mq => MediaQuery.of(this);
  Size get screenSize => mq.size;
  EdgeInsets get padding => mq.padding;

  /// Show a beautiful top snackbar.
  void showTopSnack(String message, {AppNotificationType type = AppNotificationType.message}) {
    AppNotifications.show(this, message: message, type: type);
  }

  /// Legacy showSnack updated to use top snackbar for consistency.
  void showSnack(String message, {bool isError = false}) {
    showTopSnack(
      message,
      type: isError ? AppNotificationType.error : AppNotificationType.success,
    );
  }
}
