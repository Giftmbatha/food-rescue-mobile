import 'dart:async';
import 'dart:io';

class AppException implements Exception {
  final String message;
  final int? statusCode;
  final dynamic details;

  const AppException(
    this.message, {
    this.statusCode,
    this.details,
  });

  @override
  String toString() => message;
}

class ApiException extends AppException {
  const ApiException(
    super.message, {
    super.statusCode,
    super.details,
  });
}

/// Whether [error] means the device could not reach the server (offline,
/// timeout, or a transient server failure) and cached data may be used.
///
/// Authentication failures (401/403) and validation errors (4xx) are not
/// offline failures and are surfaced to the caller instead.
bool isOfflineFailure(Object error) {
  if (error is ApiException) {
    final code = error.statusCode;

    if (code == null) {
      return true;
    }

    return code >= 500 || code == 408 || code == 429;
  }

  return error is SocketException ||
      error is TimeoutException ||
      error is HttpException;
}
