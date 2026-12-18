import 'nuxie_exception.dart';

/// Navigation mode applied when a hosted web surface returns control to a native route.
enum WebReturnMode {
  push('push'),
  replace('replace'),
  go('go');

  const WebReturnMode(this.wireValue);

  final String wireValue;

  static WebReturnMode? fromWireValue(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) return null;
    for (final mode in values) {
      if (mode.wireValue == normalized) return mode;
    }
    return null;
  }
}

/// Server-side lifecycle state reported by `GET /v1/web/sessions/:id/status`.
enum WebSessionLifecycleStatus {
  prepared('prepared'),
  opened('opened'),
  completed('completed'),
  cancelled('cancelled'),
  expired('expired');

  const WebSessionLifecycleStatus(this.wireValue);

  final String wireValue;

  static WebSessionLifecycleStatus? fromWireValue(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) return null;
    for (final status in values) {
      if (status.wireValue == normalized) return status;
    }
    return null;
  }
}

final class WebClaimFeatureAccess {
  const WebClaimFeatureAccess({
    required this.active,
    this.unlimited = false,
    this.balance,
    this.endsAtMs,
  });

  final bool active;
  final bool unlimited;
  final int? balance;
  final int? endsAtMs;

  @override
  bool operator ==(Object other) =>
      other is WebClaimFeatureAccess &&
      active == other.active &&
      unlimited == other.unlimited &&
      balance == other.balance &&
      endsAtMs == other.endsAtMs;

  @override
  int get hashCode => Object.hash(active, unlimited, balance, endsAtMs);
}

final class WebClaimContext {
  WebClaimContext({
    this.experienceId,
    this.productId,
    this.returnScreen,
    Map<String, Object> quizAnswers = const {},
    Map<String, String> attribution = const {},
    Map<String, Object> values = const {},
  }) : quizAnswers = Map.unmodifiable(quizAnswers),
       attribution = Map.unmodifiable(attribution),
       values = Map.unmodifiable(values);

  final String? experienceId;
  final String? productId;
  final String? returnScreen;
  final Map<String, Object> quizAnswers;
  final Map<String, String> attribution;
  final Map<String, Object> values;
}

final class WebClaimRedemptionResult {
  WebClaimRedemptionResult({
    required this.status,
    required this.outcome,
    required this.kind,
    this.personId,
    this.verifiedEmail,
    this.stripeCustomerId,
    Map<String, bool> entitlements = const {},
    Map<String, WebClaimFeatureAccess> features = const {},
    Map<String, Object?> customerProperties = const {},
    this.webContext,
    this.authoredExperienceId,
    this.returnRoute,
    Map<String, String>? returnParams,
    this.returnMode,
    Map<String, Object?>? persistedState,
    this.sessionId,
    this.cancelled = false,
  }) : entitlements = Map.unmodifiable(entitlements),
       features = Map.unmodifiable(features),
       customerProperties = _freezeJsonMap(customerProperties),
       returnParams = returnParams == null
           ? null
           : Map<String, String>.unmodifiable(returnParams),
       persistedState = persistedState == null
           ? null
           : _freezeJsonMap(persistedState);

  final String status;
  final String outcome;
  final String kind;
  final String? personId;
  final String? verifiedEmail;
  final String? stripeCustomerId;
  final Map<String, bool> entitlements;
  final Map<String, WebClaimFeatureAccess> features;
  final Map<String, Object?> customerProperties;
  final WebClaimContext? webContext;
  final String? authoredExperienceId;
  final String? returnRoute;
  final Map<String, String>? returnParams;
  final WebReturnMode? returnMode;
  final Map<String, Object?>? persistedState;
  final String? sessionId;
  final bool cancelled;

  bool get isWebSessionReturn => kind == 'web_session_return';
}

final class NativeWebClaimRedemption {
  const NativeWebClaimRedemption({
    required this.session,
    required this.identityGeneration,
    required this.value,
  });

  final String session;
  final int identityGeneration;
  final WebClaimRedemptionResult value;
}

final class NativeWebClaimFailure {
  const NativeWebClaimFailure({
    required this.session,
    required this.identityGeneration,
    required this.error,
  });

  final String session;
  final int identityGeneration;
  final WebFunnelException error;
}

/// Parameters for preparing or opening an App-to-Web surface session.
///
/// Callers must supply [targetRoute] or [productId]. When [targetRoute] is set,
/// either [authoredExperienceId] or [experienceId] is required.
final class WebSessionRequest {
  WebSessionRequest({
    this.authoredExperienceId,
    this.experienceId,
    this.experienceVersionId,
    this.targetRoute,
    Map<String, String>? targetParams,
    this.targetQuery,
    Map<String, Object?>? persistedState,
    this.productId,
    this.locale,
    this.customerEmail,
  }) : targetParams = targetParams == null
           ? null
           : Map<String, String>.unmodifiable(targetParams),
       persistedState = persistedState == null
           ? null
           : _freezeJsonMap(persistedState);

  final String? authoredExperienceId;
  final String? experienceId;
  final String? experienceVersionId;
  final String? targetRoute;
  final Map<String, String>? targetParams;
  final String? targetQuery;
  final Map<String, Object?>? persistedState;
  final String? productId;
  final String? locale;
  final String? customerEmail;
}

/// Pre-staged App-to-Web surface session returned by `prepareWebSession`.
final class WebSession {
  const WebSession({
    required this.sessionId,
    required this.sessionUrl,
    required this.expiresAtMs,
    this.precreatedStripeSessionId,
  });

  final String sessionId;
  final String sessionUrl;
  final int expiresAtMs;
  final String? precreatedStripeSessionId;

  @override
  bool operator ==(Object other) =>
      other is WebSession &&
      sessionId == other.sessionId &&
      sessionUrl == other.sessionUrl &&
      expiresAtMs == other.expiresAtMs &&
      precreatedStripeSessionId == other.precreatedStripeSessionId;

  @override
  int get hashCode =>
      Object.hash(sessionId, sessionUrl, expiresAtMs, precreatedStripeSessionId);
}

/// Lifecycle snapshot returned by `getWebSessionStatus`.
final class WebSessionStatus {
  WebSessionStatus({
    required this.sessionId,
    required this.status,
    this.authoredExperienceId,
    this.targetRoute,
    this.returnRoute,
    Map<String, String>? returnParams,
    this.returnMode,
    Map<String, Object?>? persistedState,
    this.claimToken,
    this.completedAtMs,
    required this.expiresAtMs,
  }) : returnParams = returnParams == null
           ? null
           : Map<String, String>.unmodifiable(returnParams),
       persistedState = persistedState == null
           ? null
           : _freezeJsonMap(persistedState);

  final String sessionId;
  final WebSessionLifecycleStatus status;
  final String? authoredExperienceId;
  final String? targetRoute;
  final String? returnRoute;
  final Map<String, String>? returnParams;
  final WebReturnMode? returnMode;
  final Map<String, Object?>? persistedState;
  final String? claimToken;
  final int? completedAtMs;
  final int expiresAtMs;
}

const int _maxWebJsonDepth = 64;

Map<String, Object?> _freezeJsonMap(Map<String, Object?> input) {
  if (input.isEmpty) return const {};
  return _freezeValue(input, Set<Object>.identity(), 0) as Map<String, Object?>;
}

Object? _freezeValue(Object? value, Set<Object> ancestors, int depth) {
  if (depth > _maxWebJsonDepth) {
    throw ArgumentError(
      'JSON value exceeds maximum nesting depth of $_maxWebJsonDepth',
    );
  }
  if (value == null ||
      value is String ||
      value is bool ||
      value is int ||
      value is double) {
    return value;
  }
  if (value is List) {
    if (!ancestors.add(value)) {
      throw ArgumentError('Cyclic JSON value');
    }
    try {
      return List<Object?>.unmodifiable([
        for (final item in value) _freezeValue(item, ancestors, depth + 1),
      ]);
    } finally {
      ancestors.remove(value);
    }
  }
  if (value is Map) {
    if (!ancestors.add(value)) {
      throw ArgumentError('Cyclic JSON value');
    }
    try {
      final result = <String, Object?>{};
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) {
          throw ArgumentError('JSON map keys must be strings');
        }
        result[key] = _freezeValue(entry.value, ancestors, depth + 1);
      }
      return Map<String, Object?>.unmodifiable(result);
    } finally {
      ancestors.remove(value);
    }
  }
  return value;
}
