class NuxieException implements Exception {
  const NuxieException({
    required this.code,
    required this.message,
    this.details,
  });

  final String code;
  final String message;
  final String? details;

  @override
  String toString() =>
      'NuxieException(code: $code, message: $message, details: $details)';
}

final class WebFunnelException extends NuxieException {
  const WebFunnelException({
    required super.code,
    required super.message,
    this.statusCode,
    this.manageUrl,
    this.retryAfterMs,
    this.isRetryable = false,
    super.details,
  });

  final int? statusCode;
  final String? manageUrl;
  final int? retryAfterMs;
  final bool isRetryable;

  @override
  String toString() =>
      'WebFunnelException(code: $code, message: $message, statusCode: $statusCode, isRetryable: $isRetryable)';
}
