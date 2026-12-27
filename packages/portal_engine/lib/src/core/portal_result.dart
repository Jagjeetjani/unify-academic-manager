enum PortalErrorCode {
  ok,
  invalidCredentials,
  captchaRequired,
  captchaRejected,
  sessionExpired,
  sessionRefused,
  networkError,
  timeout,
  rateLimited,
  parseError,
  portalDown,
  insecureConnection,
  unsupported,
  cancelled,
}

class PortalFailure {
  const PortalFailure({
    required this.code,
    required this.message,
    this.details,
    this.statusCode,
  });

  final PortalErrorCode code;
  final String message;
  final String? details;
  final int? statusCode;

  @override
  String toString() =>
      'PortalFailure(code: ${code.name}, status: $statusCode, message: $message)';
}

/// Typed result wrapper so UI and sync workers handle every failure cleanly.
sealed class PortalResult<T> {
  const PortalResult();

  bool get isOk => this is PortalOk<T>;
  bool get isErr => this is PortalErr<T>;

  T? get dataOrNull => switch (this) {
        PortalOk<T>(value: final v) => v,
        PortalErr<T>() => null,
      };

  PortalFailure? get failureOrNull => switch (this) {
        PortalOk<T>() => null,
        PortalErr<T>(failure: final f) => f,
      };

  R fold<R>({
    required R Function(T value) ok,
    required R Function(PortalFailure failure) err,
  }) =>
      switch (this) {
        PortalOk<T>(value: final v) => ok(v),
        PortalErr<T>(failure: final f) => err(f),
      };
}

final class PortalOk<T> extends PortalResult<T> {
  const PortalOk(this.value);
  final T value;
}

final class PortalErr<T> extends PortalResult<T> {
  const PortalErr(this.failure);
  final PortalFailure failure;
}
