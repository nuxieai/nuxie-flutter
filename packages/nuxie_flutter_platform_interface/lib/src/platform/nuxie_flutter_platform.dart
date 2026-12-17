import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../models/feature_models.dart';
import '../models/journey_models.dart';
import '../models/nuxie_configuration.dart';
import '../models/purchase_models.dart';
import '../models/web_funnel_models.dart';

abstract class NuxieFlutterPlatform extends PlatformInterface {
  NuxieFlutterPlatform() : super(token: _token);

  static final Object _token = Object();
  static NuxieFlutterPlatform _instance = _UnsupportedNuxieFlutterPlatform();

  static bool get isRegistered =>
      _instance is! _UnsupportedNuxieFlutterPlatform;

  static NuxieFlutterPlatform get instance => _instance;

  static set instance(NuxieFlutterPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Stream<NativeFeatureSnapshot> get featureSnapshots;
  Stream<NuxieAppAction> get appActions;
  Stream<WebClaimRedemptionResult> get webClaimRedemptions;
  Stream<NuxiePurchaseRequest> get purchaseRequests;
  Stream<NuxieRestoreRequest> get restoreRequests;

  Future<NuxieVersions> configure({
    required String session,
    required String apiKey,
    required NuxieConfiguration options,
    required bool usingPurchaseController,
    required String wrapperVersion,
  });

  Future<RestoreResult> restorePurchases();
  Future<void> shutdown();

  Future<void> identify(
    String distinctId, {
    Map<String, Object?>? userProperties,
    Map<String, Object?>? userPropertiesSetOnce,
  });

  Future<void> reset();
  Future<String> getDistinctId();
  Future<String> getAnonymousId();
  Future<bool> getIsIdentified();

  Future<void> trigger(String event, {Map<String, Object?>? properties});

  Future<void> dismiss();
  Future<bool> navigate(String url);

  Future<bool> canHandleWebClaimUrl(String url, {String? claimQueryParameter});
  Future<WebClaimRedemptionResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  });
  Future<WebClaimRedemptionResult?> handleIntent({String? claimQueryParameter});
  Future<WebClaimRedemptionResult> redeemWebClaim(String token);
  Future<WebBreakoutSession> prepareWebBreakout(WebBreakoutRequest request);
  Future<void> openWebBreakout(WebBreakoutSession session);
  Future<WebBreakoutSession> startWebBreakout(WebBreakoutRequest request);

  Future<FeatureAccess> hasFeature(
    String featureId, {
    int requiredBalance = 1,
    bool refresh = false,
  });

  Future<SpendResult> spendFeature(
    String featureId, {
    int amount = 1,
    String? operation,
  });

  Future<Map<String, FeatureAccess>> refreshFeatures();

  Future<void> completePurchase(String requestId, PurchaseResult result);
  Future<void> completeRestore(String requestId, RestoreResult result);
}

class _UnsupportedNuxieFlutterPlatform extends NuxieFlutterPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Nuxie requires iOS or Android.');
}
