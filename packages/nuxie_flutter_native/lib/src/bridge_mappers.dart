import 'dart:convert';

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
  previewMode: options.previewMode.name,
  previewOverlayEnabled: options.previewOverlayEnabled,
  previewUrlScheme: options.previewUrlScheme,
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
  customerProperties:
      _decodeJsonObject(
        value.customerPropertiesJson,
        'webClaimRedemption.customerPropertiesJson',
      ) ??
      const {},
  webContext: value.webContext == null
      ? null
      : fromWebClaimContext(value.webContext!),
  authoredExperienceId: value.authoredExperienceId,
  returnRoute: value.returnRoute,
  returnParams: value.returnParams == null
      ? null
      : _stringMap(value.returnParams),
  returnMode: _parseWebReturnMode(
    value.returnMode,
    'webClaimRedemption.returnMode',
  ),
  persistedState: _decodeJsonObject(
    value.persistedStateJson,
    'webClaimRedemption.persistedStateJson',
  ),
  sessionId: value.sessionId,
  cancelled: value.cancelled ?? false,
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

NativeWebClaimFailure fromWebClaimFailureEvent(PWebClaimFailureEvent value) =>
    NativeWebClaimFailure(
      session: requiredField(value.session, 'session'),
      identityGeneration: requiredField(
        value.identityGeneration,
        'identityGeneration',
      ),
      error: WebFunnelException(
        code: requiredField(value.code, 'webClaimFailure.code'),
        message: requiredField(value.message, 'webClaimFailure.message'),
        statusCode: value.statusCode,
        manageUrl: value.manageUrl,
        retryAfterMs: value.retryAfterMs,
        isRetryable: value.isRetryable ?? false,
      ),
    );

PreviewSession fromPreviewSession(PPreviewSession value) {
  final sessionId = requiredField(value.sessionId, 'previewSession.sessionId');
  final rawTargetKind = requiredField(
    value.targetKind,
    'previewSession.targetKind',
  );
  final targetKind = PreviewTargetKind.fromWireValue(rawTargetKind);
  if (targetKind == null) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown PreviewTargetKind: $rawTargetKind.',
    );
  }
  final rawPinMode = requiredField(value.pinMode, 'previewSession.pinMode');
  final pinMode = PreviewPinMode.fromWireValue(rawPinMode);
  if (pinMode == null) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown PreviewPinMode: $rawPinMode.',
    );
  }
  final stateGeneration = requiredField(
    value.stateGeneration,
    'previewSession.stateGeneration',
  );
  final rawNamespace = value.namespace;
  final namespace = (rawNamespace != null && rawNamespace.isNotEmpty)
      ? rawNamespace
      : 'ps:${sessionId}_g$stateGeneration';
  return PreviewSession(
    sessionId: sessionId,
    targetKind: targetKind,
    draftId: value.draftId,
    draftName: value.draftName,
    draftSlug: value.draftSlug,
    targetReleaseId: value.targetReleaseId,
    pinMode: pinMode,
    buildId: value.buildId,
    stateGeneration: stateGeneration,
    clockOffsetSecs: requiredField(
      value.clockOffsetSecs,
      'previewSession.clockOffsetSecs',
    ),
    expiresAtMs: requiredField(value.expiresAtMs, 'previewSession.expiresAtMs'),
    initialExperienceId: value.initialExperienceId,
    lastPushedExperienceId: value.lastPushedExperienceId,
    pushSeq: requiredField(value.pushSeq, 'previewSession.pushSeq'),
    deviceName: value.deviceName,
    namespace: namespace,
  );
}

PreviewSessionState fromPreviewSessionState(PPreviewSessionState value) {
  final status = requiredField(value.status, 'previewSessionState.status');
  return switch (status) {
    'inactive' => const PreviewSessionState.inactive(),
    'active' => PreviewSessionState.active(
      fromPreviewSession(
        requiredField(value.session, 'previewSessionState.session'),
      ),
    ),
    'ended' => PreviewSessionState.ended(
      session: value.session == null
          ? null
          : fromPreviewSession(value.session!),
      reason: requiredField(value.reason, 'previewSessionState.reason'),
      message: requiredField(value.message, 'previewSessionState.message'),
    ),
    _ => throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown preview session state: $status.',
    ),
  };
}

NativePreviewSessionState fromPreviewSessionStateEvent(
  PPreviewSessionStateEvent value,
) => NativePreviewSessionState(
  session: requiredField(value.session, 'session'),
  value: fromPreviewSessionState(requiredField(value.state, 'state')),
);

NuxieDeepLinkResult fromDeepLinkResult(PDeepLinkResult value) {
  final kind = requiredField(value.kind, 'deepLinkResult.kind');
  return switch (kind) {
    'preview' => NuxieDeepLinkResult.preview(
      fromPreviewSession(
        requiredField(value.previewSession, 'deepLinkResult.previewSession'),
      ),
    ),
    'webClaim' => NuxieDeepLinkResult.webClaim(
      fromWebClaimRedemptionResult(
        requiredField(value.webClaim, 'deepLinkResult.webClaim'),
      ),
    ),
    _ => throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown deep link result kind: $kind.',
    ),
  };
}

PWebSessionRequest toWebSessionRequest(WebSessionRequest value) =>
    PWebSessionRequest(
      authoredExperienceId: value.authoredExperienceId,
      experienceId: value.experienceId,
      experienceVersionId: value.experienceVersionId,
      targetRoute: value.targetRoute,
      targetParams: value.targetParams == null || value.targetParams!.isEmpty
          ? null
          : Map<String?, String?>.from(value.targetParams!),
      targetQuery: value.targetQuery,
      persistedStateJson:
          value.persistedState == null || value.persistedState!.isEmpty
          ? null
          : jsonEncode(value.persistedState),
      productId: value.productId,
      locale: value.locale,
      customerEmail: value.customerEmail,
    );

WebSession fromWebSession(PWebSession value) => WebSession(
  sessionId: requiredField(value.sessionId, 'webSession.sessionId'),
  sessionUrl: requiredField(value.sessionUrl, 'webSession.sessionUrl'),
  expiresAtMs: requiredField(value.expiresAtMs, 'webSession.expiresAtMs'),
  precreatedStripeSessionId: value.precreatedStripeSessionId,
);

PWebSession toWebSession(WebSession value) => PWebSession(
  sessionId: value.sessionId,
  sessionUrl: value.sessionUrl,
  expiresAtMs: value.expiresAtMs,
  precreatedStripeSessionId: value.precreatedStripeSessionId,
);

WebSessionStatus fromWebSessionStatus(PWebSessionStatus value) {
  final rawStatus = requiredField(value.status, 'webSessionStatus.status');
  final status = WebSessionLifecycleStatus.fromWireValue(rawStatus);
  if (status == null) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown WebSessionLifecycleStatus: $rawStatus.',
    );
  }
  return WebSessionStatus(
    sessionId: requiredField(value.sessionId, 'webSessionStatus.sessionId'),
    status: status,
    authoredExperienceId: value.authoredExperienceId,
    targetRoute: value.targetRoute,
    returnRoute: value.returnRoute,
    returnParams: value.returnParams == null
        ? null
        : _stringMap(value.returnParams),
    returnMode: _parseWebReturnMode(
      value.returnMode,
      'webSessionStatus.returnMode',
    ),
    persistedState: _decodeJsonObject(
      value.persistedStateJson,
      'webSessionStatus.persistedStateJson',
    ),
    claimToken: value.claimToken,
    completedAtMs: value.completedAtMs,
    expiresAtMs: requiredField(
      value.expiresAtMs,
      'webSessionStatus.expiresAtMs',
    ),
  );
}

WebReturnMode? _parseWebReturnMode(String? raw, String field) {
  if (raw == null || raw.isEmpty) return null;
  final mode = WebReturnMode.fromWireValue(raw);
  if (mode == null) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown WebReturnMode for $field: $raw.',
    );
  }
  return mode;
}

Map<String, Object?>? _decodeJsonObject(String? raw, String field) {
  if (raw == null || raw.isEmpty) return null;
  final decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Expected JSON object for $field.',
    );
  }
  return Map<String, Object?>.unmodifiable(
    decoded.map((key, value) => MapEntry(key.toString(), value)),
  );
}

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

PNuxExternKey toPigeonExternKey(NuxExternKey key) =>
    PNuxExternKey(library: key.library, name: key.name);

NuxOutcomeEvent fromNuxOutcomeEvent(PNuxOutcomeEvent value) {
  final sessionId = requiredField(value.sessionId, 'nuxOutcome.sessionId');
  final kind = requiredField(value.kind, 'nuxOutcome.kind');
  final outcome = switch (kind) {
    'exited' => const NuxOutcome.exited(),
    'dismissed' => NuxOutcome.dismissed(reason: value.reason),
    'failed' => NuxOutcome.failed(
      code: value.errorCode ?? 'error',
      message: value.errorMessage ?? 'Standalone Nux execution failed.',
    ),
    _ => throw NuxieException(
      code: 'incompatibleNativeContract',
      message: 'Unknown standalone Nux outcome kind: $kind.',
    ),
  };
  return NuxOutcomeEvent(sessionId: sessionId, outcome: outcome);
}

NuxExternCallEvent fromNuxExternCallRequest(PNuxExternCallRequest value) {
  final requestId = requiredField(value.requestId, 'nuxExternCall.requestId');
  final sessionId = requiredField(value.sessionId, 'nuxExternCall.sessionId');
  final kind = requiredField(value.kind, 'nuxExternCall.kind');
  final name = requiredField(value.name, 'nuxExternCall.name');
  final awaited = value.awaited ?? (kind == 'source');
  final argumentsJson = value.argumentsJson;
  final arguments = (argumentsJson == null || argumentsJson.isEmpty)
      ? const <String, NuxValue>{}
      : decodeNuxValueMap(argumentsJson);
  return NuxExternCallEvent(
    requestId: requestId,
    sessionId: sessionId,
    kind: kind,
    call: NuxExternCall(
      library: value.library,
      name: name,
      awaited: awaited,
      arguments: arguments,
    ),
  );
}

PNuxExternResult toPigeonExternResult(NuxCallResult result) => switch (result) {
  NuxCallOk(:final value) => PNuxExternResult(
    kind: 'ok',
    valueJson: value == null ? null : jsonEncode(value.toTaggedJson()),
  ),
  NuxCallFields(:final values) => PNuxExternResult(
    kind: 'fields',
    fieldsJson: jsonEncode([
      for (final item in values) item.toTaggedJson(),
    ]),
  ),
  NuxCallFailure(:final code, :final reason, :final message) =>
    PNuxExternResult(
      kind: 'failure',
      failureCode: code.wireValue,
      reason: reason,
      message: message,
    ),
};

NuxStoreRequestEvent fromNuxStoreRequest(PNuxStoreRequest value) =>
    NuxStoreRequestEvent(
      requestId: requiredField(value.requestId, 'nuxStoreRequest.requestId'),
      sessionId: requiredField(value.sessionId, 'nuxStoreRequest.sessionId'),
      operation: requiredField(value.operation, 'nuxStoreRequest.operation'),
      productId: value.productId,
    );

PNuxStoreProductResponse toPigeonStoreProductResponse(
  NuxStoreProductResult result,
) {
  if (result.errorCode != null) {
    return PNuxStoreProductResponse(
      found: false,
      errorCode: result.errorCode!.name,
      errorMessage: result.errorMessage ?? 'Store product lookup failed.',
    );
  }
  final product = result.product;
  if (product == null) {
    return PNuxStoreProductResponse(found: false);
  }
  final offer = product.offer;
  return PNuxStoreProductResponse(
    found: true,
    product: PNuxStoreProduct(
      id: product.id,
      title: product.title,
      price: product.price,
      period: product.period,
      perMonth: product.perMonth,
      owned: product.owned,
      offer: offer == null
          ? null
          : PNuxStoreOffer(
              kind: offer.kind.wireValue,
              price: offer.price,
              period: offer.period,
              units: offer.units,
              periods: offer.periods,
              eligible: offer.eligible,
            ),
    ),
  );
}

PNuxStoreHasResponse toPigeonStoreHasResponse(NuxStoreHasResult result) {
  if (result.errorCode != null) {
    return PNuxStoreHasResponse(
      owned: false,
      errorCode: result.errorCode!.name,
      errorMessage: result.errorMessage ?? 'Store entitlement lookup failed.',
    );
  }
  return PNuxStoreHasResponse(owned: result.owned);
}

NuxIntrinsicSizeEvent fromNuxIntrinsicSizeEvent(PNuxIntrinsicSizeEvent value) =>
    NuxIntrinsicSizeEvent(
      sessionId: requiredField(value.sessionId, 'nuxIntrinsicSize.sessionId'),
      width: requiredField(value.width, 'nuxIntrinsicSize.width'),
      height: requiredField(value.height, 'nuxIntrinsicSize.height'),
    );
