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
  String? webCheckoutRouting;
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
  PWebClaimContext? webContext;
  String? breakoutId;
}

class PWebClaimRedemptionEvent {
  String? session;
  int? identityGeneration;
  PWebClaimRedemptionResult? result;
}

class PWebBreakoutRequest {
  String? experienceId;
  String? productId;
  String? variantId;
  String? locale;
  Map<String?, Object?>? screenState;
  String? customerEmail;
}

class PWebBreakoutSession {
  String? breakoutId;
  String? entryUrl;
  int? expiresAtMs;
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
  PWebClaimRedemptionResult? handleDeepLink(
    String url,
    String? claimQueryParameter,
  );

  @async
  PWebClaimRedemptionResult? handleIntent(String? claimQueryParameter);

  @async
  PWebClaimRedemptionResult redeemWebClaim(String token);

  @async
  PWebBreakoutSession prepareWebBreakout(PWebBreakoutRequest request);

  @async
  void openWebBreakout(PWebBreakoutSession session);

  @async
  PWebBreakoutSession startWebBreakout(PWebBreakoutRequest request);

  @async
  PFeatureAccess hasFeature(String featureId, int requiredBalance, bool refresh);

  @async
  PSpendResult spendFeature(String featureId, int amount, String? operation);

  @async
  Map<String?, PFeatureAccess?> refreshFeatures();

  void completePurchase(String requestId, PPurchaseResult result);

  void completeRestore(String requestId, PRestoreResult result);
}

@FlutterApi()
abstract class PNuxieFlutterApi {
  void onFeatureSnapshot(PFeatureSnapshot snapshot);

  void onAppAction(PAppAction action);

  void onWebClaimRedeemed(PWebClaimRedemptionEvent event);

  void onPurchaseRequest(PPurchaseRequest request);

  void onRestoreRequest(PRestoreRequest request);
}
