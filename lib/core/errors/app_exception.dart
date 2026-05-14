/// Base exception class for the Ping app.
///
/// All app-specific exceptions extend this so we can catch them
/// uniformly in ViewModels and show user-friendly messages.
sealed class AppException implements Exception {
  const AppException(this.message, [this.originalError]);

  final String message;
  final Object? originalError;

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown when a Firebase/API call fails.
class ApiException extends AppException {
  const ApiException(super.message, [super.originalError]);
}

/// Thrown when authentication fails or session is invalid.
class AuthException extends AppException {
  const AuthException(super.message, [super.originalError]);
}

/// Thrown when trying to create a duplicate resource (e.g., room).
class DuplicateException extends AppException {
  const DuplicateException(super.message, [super.originalError]);
}

/// Thrown when a required resource is not found.
class NotFoundException extends AppException {
  const NotFoundException(super.message, [super.originalError]);
}

/// Thrown when the device is offline and the operation requires network.
class OfflineException extends AppException {
  const OfflineException([
    super.message = 'You appear to be offline. Please check your connection.',
  ]);
}

/// Thrown when an operation is not permitted (RLS violation, etc.).
class ForbiddenException extends AppException {
  const ForbiddenException(super.message, [super.originalError]);
}
