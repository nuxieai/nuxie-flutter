import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../models/feature_models.dart';
import '../models/journey_models.dart';
import '../models/nux_models.dart';
import '../models/nuxie_configuration.dart';
import '../models/preview_models.dart';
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
  Stream<NativePreviewSessionState> get previewSessionStates =>
      const Stream.empty();
  Stream<NuxieAppAction> get appActions;
  Stream<NativeWebClaimRedemption> get webClaimRedemptions;
  Stream<NativeWebClaimFailure> get webClaimFailures => const Stream.empty();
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
  Future<bool> canHandlePreviewUrl(String url);
  Future<NuxieDeepLinkResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  });
  Future<NuxieDeepLinkResult?> handleIntent({String? claimQueryParameter});
  Future<PreviewSession> startPreviewSession(
    String token, {
    String? deviceName,
  });
  Future<PreviewSession> resetPreviewSession({bool resetClock = true});
  Future<void> exitPreviewSession();
  Future<WebClaimRedemptionResult> redeemWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  });
  Future<WebClaimRedemptionResult> redeemWebClaimToken(String token);
  Future<WebSession> prepareWebSession(WebSessionRequest request);
  Future<void> openWebSession(WebSession session);
  Future<WebSession> openWebSessionFromRequest(WebSessionRequest request);
  Future<WebSessionStatus> getWebSessionStatus(String sessionId);
  Future<void> reconcilePendingWebSession();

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

  // Standalone zero-cloud Nux APIs (never require Nuxie.configure).
  Stream<NuxOutcomeEvent> get nuxOutcomes => const Stream.empty();
  Stream<NuxExternCallEvent> get nuxExternCalls => const Stream.empty();
  Stream<NuxStoreRequestEvent> get nuxStoreRequests => const Stream.empty();
  Stream<NuxIntrinsicSizeEvent> get nuxIntrinsicSizes => const Stream.empty();

  Future<void> nuxPreload(NuxSource source) {
    throw UnimplementedError('nuxPreload() has not been implemented.');
  }

  Future<void> nuxPresent(NuxSessionStartPayload payload) {
    throw UnimplementedError('nuxPresent() has not been implemented.');
  }

  Future<void> nuxUpdateResources(
    String sessionId,
    Map<String, NuxValue> resources,
  ) {
    throw UnimplementedError('nuxUpdateResources() has not been implemented.');
  }

  Future<void> nuxSetColorScheme(
    String sessionId,
    NuxColorSchemeMode colorScheme,
  ) {
    throw UnimplementedError('nuxSetColorScheme() has not been implemented.');
  }

  Future<void> nuxUpdateHandlers(
    String sessionId, {
    required List<NuxExternKey> sendKeys,
    required List<NuxExternKey> sourceKeys,
    required bool useDefaultAppAdapter,
    required String storeMode,
  }) {
    throw UnimplementedError('nuxUpdateHandlers() has not been implemented.');
  }

  Future<void> nuxDismiss(String sessionId, {String? reason}) {
    throw UnimplementedError('nuxDismiss() has not been implemented.');
  }

  Future<bool> nuxHandleBackPress(String sessionId) async => false;

  Future<void> nuxDisposeView(String sessionId) {
    throw UnimplementedError('nuxDisposeView() has not been implemented.');
  }

  Future<void> completeNuxExternCall(String requestId, NuxCallResult result) {
    throw UnimplementedError(
      'completeNuxExternCall() has not been implemented.',
    );
  }

  Future<void> completeNuxStoreProduct(
    String requestId,
    NuxStoreProductResult result,
  ) {
    throw UnimplementedError(
      'completeNuxStoreProduct() has not been implemented.',
    );
  }

  Future<void> completeNuxStoreHas(String requestId, NuxStoreHasResult result) {
    throw UnimplementedError('completeNuxStoreHas() has not been implemented.');
  }

  Future<void> completeNuxStoreStatus(
    String requestId,
    NuxStorePurchaseStatus status,
  ) {
    throw UnimplementedError(
      'completeNuxStoreStatus() has not been implemented.',
    );
  }
}

class _UnsupportedNuxieFlutterPlatform extends NuxieFlutterPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Nuxie requires iOS or Android.');
}
