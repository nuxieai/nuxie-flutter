import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/nuxie_bridge.g.dart',
    dartOptions: DartOptions(),
    dartPackageName: 'nuxie_flutter_native',
    kotlinOut:
        'android/src/main/kotlin/io/nuxie/flutter/nativeplugin/NuxieBridge.g.kt',
    kotlinOptions: KotlinOptions(package: 'io.nuxie.flutter.nativeplugin'),
    swiftOut:
        'ios/nuxie_flutter_native/Sources/nuxie_flutter_native/NuxieBridge.g.swift',
    swiftOptions: SwiftOptions(),
  ),
)
class PConfigureRequest {
  String? session;
  String? apiKey;
  String? wrapperVersion;
  bool? usingPurchaseController;
  String? environment;
  String? logLevel;
  bool? experiencesEnabled;
  String? purchaseHandlingMode;
  String? previewMode;
  bool? previewOverlayEnabled;
  String? previewUrlScheme;
}

class PFeatureAccess {
  String? featureId;
  bool? allowed;
  bool? isMetered;
  bool? unlimited;
  int? balance;
  int? endsAtMs;
  int? staleAtMs;
}

class PSpendResult {
  String? featureId;
  String? operation;
  int? amount;
  bool? spent;
  String? reason;
  int? balance;
  bool? unlimited;
}

class PFeatureSnapshot {
  String? session;
  int? identityGeneration;
  int? revision;
  String? state;
  Map<String?, PFeatureAccess?>? all;
}

class PVersions {
  String? nativeVersion;
  int? contract;
}

class PExperienceRef {
  String? experienceId;
  String? experienceVersion;
}

class PAppAction {
  String? name;
  Map<String?, Object?>? payload;
  PExperienceRef? experience;
}

class PPurchaseRequest {
  String? requestId;
  String? platform;
  String? productId;
  String? storeProductId;
  String? basePlanId;
  String? purchaseOptionId;
  String? offerId;
  String? placementId;
  String? displayName;
  String? description;
  String? productType;
  String? period;
  int? periodCount;
  PIntroductoryTerms? introductoryTerms;
  String? displayPrice;
  String? eligibilityJws;
  String? billingPlan;
  int? timestampMs;
}

class PRestoreRequest {
  String? requestId;
  String? platform;
  int? timestampMs;
}

class PPurchaseResult {
  String? type;
  String? message;
}

class PRestoreResult {
  String? type;
  String? message;
}

class PIntroductoryTerms {
  String? price;
  String? period;
  int? periodCount;
  int? cycles;
  String? paymentMode;
  String? displayDuration;
}

class PWebClaimFeatureAccess {
  bool? active;
  bool? unlimited;
  int? balance;
  int? endsAtMs;
}

class PWebClaimContext {
  String? experienceId;
  String? productId;
  String? returnScreen;
  Map<String?, Object?>? quizAnswers;
  Map<String?, String?>? attribution;
  Map<String?, Object?>? values;
}

class PWebClaimRedemptionResult {
  String? status;
  String? outcome;
  String? kind;
  String? personId;
  String? verifiedEmail;
  String? stripeCustomerId;
  Map<String?, bool?>? entitlements;
  Map<String?, PWebClaimFeatureAccess?>? features;
  String? customerPropertiesJson;
  PWebClaimContext? webContext;
  String? authoredExperienceId;
  String? returnRoute;
  Map<String?, String?>? returnParams;
  String? returnMode;
  String? persistedStateJson;
  String? sessionId;
  bool? cancelled;
}

class PWebClaimRedemptionEvent {
  String? session;
  int? identityGeneration;
  PWebClaimRedemptionResult? result;
}

class PWebSessionRequest {
  String? authoredExperienceId;
  String? experienceId;
  String? experienceVersionId;
  String? targetRoute;
  Map<String?, String?>? targetParams;
  String? targetQuery;
  String? persistedStateJson;
  String? productId;
  String? locale;
  String? customerEmail;
}

class PWebSession {
  String? sessionId;
  String? sessionUrl;
  int? expiresAtMs;
  String? precreatedStripeSessionId;
}

class PWebSessionStatus {
  String? sessionId;
  String? status;
  String? authoredExperienceId;
  String? targetRoute;
  String? returnRoute;
  Map<String?, String?>? returnParams;
  String? returnMode;
  String? persistedStateJson;
  String? claimToken;
  int? completedAtMs;
  int? expiresAtMs;
}

class PPreviewSession {
  String? sessionId;
  String? targetKind;
  String? draftId;
  String? draftName;
  String? draftSlug;
  String? targetReleaseId;
  String? pinMode;
  String? buildId;
  int? stateGeneration;
  int? clockOffsetSecs;
  int? expiresAtMs;
  String? initialExperienceId;
  String? lastPushedExperienceId;
  int? pushSeq;
  String? deviceName;
  String? namespace;
}

class PPreviewSessionState {
  String? status;
  PPreviewSession? session;
  String? reason;
  String? message;
}

class PPreviewSessionStateEvent {
  String? session;
  PPreviewSessionState? state;
}

class PDeepLinkResult {
  String? kind;
  PPreviewSession? previewSession;
  PWebClaimRedemptionResult? webClaim;
}

@HostApi()
abstract class PNuxieHostApi {
  @async
  PVersions configure(PConfigureRequest request);

  @async
  PRestoreResult restorePurchases();

  @async
  void shutdown();

  @async
  void identify(
    String distinctId,
    Map<String?, Object?>? userProperties,
    Map<String?, Object?>? userPropertiesSetOnce,
  );

  @async
  void reset();

  @async
  String getDistinctId();

  @async
  String getAnonymousId();

  @async
  bool getIsIdentified();

  void trigger(String event, Map<String?, Object?>? properties);

  @async
  void dismiss();

  @async
  bool navigate(String url);

  @async
  bool canHandleWebClaimUrl(String url, String? claimQueryParameter);

  @async
  bool canHandlePreviewUrl(String url);

  @async
  PDeepLinkResult? handleDeepLink(
    String url,
    String? claimQueryParameter,
  );

  @async
  PDeepLinkResult? handleIntent(String? claimQueryParameter);

  @async
  PPreviewSession startPreviewSession(String token, String? deviceName);

  @async
  PPreviewSession resetPreviewSession(bool resetClock);

  @async
  void exitPreviewSession();

  @async
  PWebClaimRedemptionResult redeemWebClaimUrl(
    String url,
    String? claimQueryParameter,
  );

  @async
  PWebClaimRedemptionResult redeemWebClaimToken(String token);

  @async
  PWebSession prepareWebSession(PWebSessionRequest request);

  @async
  void openWebSession(PWebSession session);

  @async
  PWebSession openWebSessionFromRequest(PWebSessionRequest request);

  @async
  PWebSessionStatus getWebSessionStatus(String sessionId);

  @async
  void reconcilePendingWebSession();

  @async
  PFeatureAccess hasFeature(String featureId, int requiredBalance, bool refresh);

  @async
  PSpendResult spendFeature(String featureId, int amount, String? operation);

  @async
  Map<String?, PFeatureAccess?> refreshFeatures();

  void completePurchase(String requestId, PPurchaseResult result);

  void completeRestore(String requestId, PRestoreResult result);

  @async
  void nuxPreload(String sourceJson);

  @async
  void nuxPresent(String startPayloadJson);

  void nuxUpdateResources(String sessionId, String resourcesJson);

  void nuxSetColorScheme(String sessionId, String colorScheme);

  void nuxUpdateHandlers(
    String sessionId,
    List<PNuxExternKey?> sendKeys,
    List<PNuxExternKey?> sourceKeys,
    bool useDefaultAppAdapter,
    String storeMode,
  );

  @async
  void nuxDismiss(String sessionId, String? reason);

  @async
  bool nuxHandleBackPress(String sessionId);

  void nuxDisposeView(String sessionId);

  void completeNuxExternCall(String requestId, PNuxExternResult result);

  void completeNuxStoreProduct(
    String requestId,
    PNuxStoreProductResponse response,
  );

  void completeNuxStoreHas(String requestId, PNuxStoreHasResponse response);

  void completeNuxStoreStatus(String requestId, String status);
}

@FlutterApi()
abstract class PNuxieFlutterApi {
  void onFeatureSnapshot(PFeatureSnapshot snapshot);

  void onPreviewSessionState(PPreviewSessionStateEvent event);

  void onAppAction(PAppAction action);

  void onWebClaimRedeemed(PWebClaimRedemptionEvent event);

  void onWebClaimFailed(PWebClaimFailureEvent event);

  void onPurchaseRequest(PPurchaseRequest request);

  void onRestoreRequest(PRestoreRequest request);

  void onNuxOutcome(PNuxOutcomeEvent event);

  void onNuxExternCall(PNuxExternCallRequest request);

  void onNuxStoreRequest(PNuxStoreRequest request);

  void onNuxIntrinsicSize(PNuxIntrinsicSizeEvent event);
}
class PNuxExternKey {
  String? library;
  String? name;
}

class PNuxOutcomeEvent {
  String? sessionId;
  String? kind;
  String? reason;
  String? errorCode;
  String? errorMessage;
}

class PNuxExternCallRequest {
  String? requestId;
  String? sessionId;
  String? kind;
  String? library;
  String? name;
  bool? awaited;
  String? argumentsJson;
}

class PNuxExternResult {
  String? kind;
  String? valueJson;
  String? fieldsJson;
  String? failureCode;
  String? reason;
  String? message;
}

class PNuxStoreRequest {
  String? requestId;
  String? sessionId;
  String? operation;
  String? productId;
}

class PNuxStoreOffer {
  String? kind;
  String? price;
  String? period;
  double? units;
  double? periods;
  bool? eligible;
}

class PNuxStoreProduct {
  String? id;
  String? title;
  String? price;
  String? period;
  String? perMonth;
  bool? owned;
  PNuxStoreOffer? offer;
}

class PNuxStoreProductResponse {
  bool? found;
  PNuxStoreProduct? product;
  String? errorCode;
  String? errorMessage;
}

class PNuxStoreHasResponse {
  bool? owned;
  String? errorCode;
  String? errorMessage;
}

class PNuxIntrinsicSizeEvent {
  String? sessionId;
  double? width;
  double? height;
}

class PWebClaimFailureEvent {
  String? session;
  int? identityGeneration;
  String? code;
  String? message;
  int? statusCode;
  String? manageUrl;
  int? retryAfterMs;
  bool? isRetryable;
}
