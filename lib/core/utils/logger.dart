import 'dart:developer' as dev;

/// Lightweight structured logger.
///
/// Wraps dart:developer so we can swap to a real logging package
/// (e.g., logger, talker) later without touching call sites.
class Log {
  Log._();

  static void d(String tag, String message) {
    dev.log(message, name: tag, level: 500);
  }

  static void i(String tag, String message) {
    dev.log(message, name: tag, level: 800);
  }

  static void w(String tag, String message) {
    dev.log('⚠️ $message', name: tag, level: 900);
  }

  static void e(String tag, String message, [Object? error, StackTrace? stack]) {
    dev.log(
      '❌ $message',
      name: tag,
      level: 1000,
      error: error,
      stackTrace: stack,
    );
  }
}
