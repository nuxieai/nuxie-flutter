import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

import 'generated/nuxie_bridge.g.dart';

PConfigureRequest toConfigureRequest({
  required String apiKey,
  required String wrapperVersion,
  required bool usingPurchaseController,
  required NuxieConfiguration options,
  required String session,
}) => PConfigureRequest(
  session: session,
  apiKey: apiKey,
  wrapperVersion: wrapperVersion,
  usingPurchaseController: usingPurchaseController,
  environment: options.environment.name,
  logLevel: options.logLevel.name,
  experiencesEnabled: options.experiencesEnabled,
  purchaseHandlingMode: options.billing is NativeBilling
      ? (options.billing as NativeBilling).handling.name
      : 'full',
  webCheckoutRouting: switch (options.webCheckoutRouting) {
    WebCheckoutRouting.experienceControlled => 'experience_controlled',
    WebCheckoutRouting.preferWebBreakout => 'prefer_web_breakout',
  },
);

T requiredField<T>(T? value, String name) {
  if (value == null) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Native response omitted $name.',
    );
  }
  return value;
}

FeatureAccess fromFeatureAccess(PFeatureAccess value) {
  return FeatureAccess(
    featureId: requiredField(value.featureId, 'featureId'),
    allowed: requiredField(value.allowed, 'allowed'),
    isMetered: requiredField(value.isMetered, 'isMetered'),
    unlimited: requiredField(value.unlimited, 'unlimited'),
    balance: value.balance,
    endsAtMs: value.endsAtMs,
    staleAtMs: value.staleAtMs,
  );
}

SpendResult fromSpendResult(PSpendResult value) => SpendResult(
  featureId: requiredField(value.featureId, 'featureId'),
  operation: requiredField(value.operation, 'operation'),
  amount: requiredField(value.amount, 'amount'),
  spent: requiredField(value.spent, 'spent'),
  reason: value.reason,
  balance: requiredField(value.balance, 'balance'),
  unlimited: requiredField(value.unlimited, 'unlimited'),
);

Map<String, FeatureAccess> fromFeatureMap(Map<String?, PFeatureAccess?> values) {
  return Map.unmodifiable(
    values.map(
      (key, access) => MapEntry(
        requiredField(key, 'featureId'),
        fromFeatureAccess(requiredField(access, 'access')),
      ),
    ),
  );
}

NativeFeatureSnapshot fromFeatureSnapshot(PFeatureSnapshot value) =>
    NativeFeatureSnapshot(
      session: requiredField(value.session, 'session'),
      identityGeneration: requiredField(
        value.identityGeneration,
        'identityGeneration',
      ),
      revision: requiredField(value.revision, 'revision'),
      value: NuxieFeatureSnapshot(
        state: FeatureState.values.byName(requiredField(value.state, 'state')),
        all: fromFeatureMap(requiredField(value.all, 'all')),
      ),
    );

RestoreResult fromRestoreResult(PRestoreResult value) => switch (value.type) {
  'restored' => const RestoreResult.restored(),
  'no_purchases' => const RestoreResult.noPurchases(),
  'failed' => RestoreResult.failed(value.message ?? 'restoreFailed'),
  _ => throw const NuxieException(
    code: 'incompatibleNativeContract',
    message: 'Unknown restore result.',
  ),
};

NuxieAppAction fromAppAction(PAppAction value) {
  final experience = value.experience;
  if (experience == null) {
    throw StateError('App Action omitted its Experience reference');
  }
  return NuxieAppAction(
    name: requiredField(value.name, 'name'),
    payload: value.payload == null ? null : _scalarMap(value.payload),
    experience: ExperienceRef(
      experienceId: requiredField(experience.experienceId, 'experienceId'),
      experienceVersion: experience.experienceVersion,
    ),
  );
}

NuxiePurchaseRequest fromPurchaseRequest(PPurchaseRequest value) {
  return NuxiePurchaseRequest(
    requestId: requiredField(value.requestId, 'requestId'),
    platform: requiredField(value.platform, 'platform'),
    productId: requiredField(value.productId, 'productId'),
    storeProductId: requiredField(value.storeProductId, 'storeProductId'),
    basePlanId: value.basePlanId,
    purchaseOptionId: value.purchaseOptionId,
    offerId: value.offerId,
    placementId: value.placementId,
    displayName: value.displayName,
    description: value.description,
    productType: value.productType,
    period: value.period,
    periodCount: value.periodCount,
    introductoryTerms: value.introductoryTerms == null
        ? null
        : fromIntroductoryTerms(value.introductoryTerms!),
    displayPrice: value.displayPrice,
    eligibilityJws: value.eligibilityJws,
    billingPlan: value.billingPlan,
    timestampMs: requiredField(value.timestampMs, 'timestampMs'),
  );
}

NuxieRestoreRequest fromRestoreRequest(PRestoreRequest value) {
  return NuxieRestoreRequest(
    requestId: requiredField(value.requestId, 'requestId'),
    platform: requiredField(value.platform, 'platform'),
    timestampMs: requiredField(value.timestampMs, 'timestampMs'),
  );
}

PPurchaseResult toPurchaseResult(PurchaseResult value) {
  return PPurchaseResult(type: value.type.name, message: value.message);
}

PRestoreResult toRestoreResult(RestoreResult value) {
  return PRestoreResult(
    type: switch (value.type) {
      RestoreResultType.restored => 'restored',
      RestoreResultType.noPurchases => 'no_purchases',
      RestoreResultType.failed => 'failed',
    },
    message: value.message,
  );
}

Map<String, Object> _scalarMap(Map<String?, Object?>? values) {
  final result = <String, Object>{};
  for (final entry in values?.entries ?? const <MapEntry<String?, Object?>>[]) {
    final key = entry.key;
    final value = entry.value;
    if (key != null && value != null) {
      result[key] = value;
    }
  }
  return result;
}

NuxieIntroductoryTerms fromIntroductoryTerms(PIntroductoryTerms value) =>
    NuxieIntroductoryTerms(
      price: requiredField(value.price, 'introductoryTerms.price'),
      period: requiredField(value.period, 'introductoryTerms.period'),
      periodCount: requiredField(
        value.periodCount,
        'introductoryTerms.periodCount',
      ),
      cycles: requiredField(value.cycles, 'introductoryTerms.cycles'),
      paymentMode: requiredField(
        value.paymentMode,
        'introductoryTerms.paymentMode',
      ),
      displayDuration: requiredField(
        value.displayDuration,
        'introductoryTerms.displayDuration',
      ),
    );

WebClaimFeatureAccess fromWebClaimFeatureAccess(PWebClaimFeatureAccess value) =>
    WebClaimFeatureAccess(
      active: requiredField(value.active, 'webClaimFeatureAccess.active'),
      unlimited: value.unlimited ?? false,
      balance: value.balance,
      endsAtMs: value.endsAtMs,
    );

WebClaimContext fromWebClaimContext(PWebClaimContext value) => WebClaimContext(
  experienceId: value.experienceId,
  productId: value.productId,
  returnScreen: value.returnScreen,
  quizAnswers: _scalarMap(value.quizAnswers),
  attribution: _stringMap(value.attribution),
  values: _scalarMap(value.values),
);

WebClaimRedemptionResult fromWebClaimRedemptionResult(
  PWebClaimRedemptionResult value,
) => WebClaimRedemptionResult(
  status: requiredField(value.status, 'webClaimRedemption.status'),
  outcome: requiredField(value.outcome, 'webClaimRedemption.outcome'),
  kind: requiredField(value.kind, 'webClaimRedemption.kind'),
  personId: value.personId,
  verifiedEmail: value.verifiedEmail,
  stripeCustomerId: value.stripeCustomerId,
  entitlements: _boolMap(value.entitlements),
  features: _webClaimFeatureMap(value.features),
  webContext: value.webContext == null
      ? null
      : fromWebClaimContext(value.webContext!),
  breakoutId: value.breakoutId,
);

NativeWebClaimRedemption fromWebClaimRedemptionEvent(
  PWebClaimRedemptionEvent value,
) => NativeWebClaimRedemption(
  session: requiredField(value.session, 'session'),
  identityGeneration: requiredField(
    value.identityGeneration,
    'identityGeneration',
  ),
  value: fromWebClaimRedemptionResult(requiredField(value.result, 'result')),
);

PWebBreakoutRequest toWebBreakoutRequest(WebBreakoutRequest value) =>
    PWebBreakoutRequest(
      experienceId: value.experienceId,
      productId: value.productId,
      variantId: value.variantId,
      locale: value.locale,
      screenState: value.screenState.isEmpty
          ? null
          : Map<String?, Object?>.from(value.screenState),
      customerEmail: value.customerEmail,
    );

WebBreakoutSession fromWebBreakoutSession(PWebBreakoutSession value) =>
    WebBreakoutSession(
      breakoutId: requiredField(value.breakoutId, 'webBreakoutSession.breakoutId'),
      entryUrl: requiredField(value.entryUrl, 'webBreakoutSession.entryUrl'),
      expiresAtMs: requiredField(value.expiresAtMs, 'webBreakoutSession.expiresAtMs'),
    );

PWebBreakoutSession toWebBreakoutSession(WebBreakoutSession value) =>
    PWebBreakoutSession(
      breakoutId: value.breakoutId,
      entryUrl: value.entryUrl,
      expiresAtMs: value.expiresAtMs,
    );

Map<String, String> _stringMap(Map<String?, String?>? values) {
  final result = <String, String>{};
  for (final entry in values?.entries ?? const <MapEntry<String?, String?>>[]) {
    final key = entry.key;
    final value = entry.value;
    if (key != null && value != null) {
      result[key] = value;
    }
  }
  return result;
}

Map<String, bool> _boolMap(Map<String?, bool?>? values) {
  final result = <String, bool>{};
  for (final entry in values?.entries ?? const <MapEntry<String?, bool?>>[]) {
    final key = entry.key;
    final value = entry.value;
    if (key != null && value != null) {
      result[key] = value;
    }
  }
  return result;
}

Map<String, WebClaimFeatureAccess> _webClaimFeatureMap(
  Map<String?, PWebClaimFeatureAccess?>? values,
) {
  final result = <String, WebClaimFeatureAccess>{};
  for (final entry
      in values?.entries ?? const <MapEntry<String?, PWebClaimFeatureAccess?>>[]) {
    final key = entry.key;
    final value = entry.value;
    if (key != null && value != null) {
      result[key] = fromWebClaimFeatureAccess(value);
    }
  }
  return result;
}
