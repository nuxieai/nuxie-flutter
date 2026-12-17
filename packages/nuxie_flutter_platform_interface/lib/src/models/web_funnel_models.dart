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
    this.webContext,
    this.breakoutId,
  }) : entitlements = Map.unmodifiable(entitlements),
       features = Map.unmodifiable(features);

  final String status;
  final String outcome;
  final String kind;
  final String? personId;
  final String? verifiedEmail;
  final String? stripeCustomerId;
  final Map<String, bool> entitlements;
  final Map<String, WebClaimFeatureAccess> features;
  final WebClaimContext? webContext;
  final String? breakoutId;

  bool get isBreakoutReturn => kind == 'breakout_return';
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

final class WebBreakoutRequest {
  WebBreakoutRequest({
    required this.experienceId,
    required this.productId,
    this.variantId,
    this.locale,
    Map<String, Object> screenState = const {},
    this.customerEmail,
  }) : screenState = Map.unmodifiable(screenState);

  final String experienceId;
  final String productId;
  final String? variantId;
  final String? locale;
  final Map<String, Object> screenState;
  final String? customerEmail;
}

final class WebBreakoutSession {
  const WebBreakoutSession({
    required this.breakoutId,
    required this.entryUrl,
    required this.expiresAtMs,
  });

  final String breakoutId;
  final String entryUrl;
  final int expiresAtMs;

  @override
  bool operator ==(Object other) =>
      other is WebBreakoutSession &&
      breakoutId == other.breakoutId &&
      entryUrl == other.entryUrl &&
      expiresAtMs == other.expiresAtMs;

  @override
  int get hashCode => Object.hash(breakoutId, entryUrl, expiresAtMs);
}
