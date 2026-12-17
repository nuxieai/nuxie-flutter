import 'dart:async';

import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

import 'bridge_mappers.dart';
import 'generated/nuxie_bridge.g.dart';

void registerNuxieFlutterNative() {
  NuxieFlutterNativePlatform.registerWith();
}

class NuxieFlutterNativePlatform {
  static void registerWith() {
    NuxieFlutterPlatform.instance = NuxieFlutterNativePlatformImpl();
  }
}

class NuxieFlutterNativePlatformImpl extends NuxieFlutterPlatform {
  NuxieFlutterNativePlatformImpl({PNuxieHostApi? hostApi})
    : _hostApi = hostApi ?? PNuxieHostApi(),
      super() {
    PNuxieFlutterApi.setUp(_callbacks);
  }

  final PNuxieHostApi _hostApi;
  final StreamController<NativeFeatureSnapshot> _featureSnapshots =
      StreamController<NativeFeatureSnapshot>.broadcast();
  final StreamController<NuxieAppAction> _appActions =
      StreamController<NuxieAppAction>.broadcast();
  final StreamController<WebClaimRedemptionResult> _webClaims =
      StreamController<WebClaimRedemptionResult>.broadcast();
  final StreamController<NuxiePurchaseRequest> _purchases =
      StreamController<NuxiePurchaseRequest>.broadcast();
  final StreamController<NuxieRestoreRequest> _restores =
      StreamController<NuxieRestoreRequest>.broadcast();

  late final _NuxieFlutterCallbacks _callbacks = _NuxieFlutterCallbacks(
    onFeatureSnapshotCallback: _featureSnapshots.add,
    onFeatureError: _featureSnapshots.addError,
    onAppActionCallback: _appActions.add,
    onWebClaimRedeemedCallback: _webClaims.add,
    onPurchaseRequestCallback: _purchases.add,
    onRestoreRequestCallback: _restores.add,
  );

  @override
  Stream<NativeFeatureSnapshot> get featureSnapshots =>
      _featureSnapshots.stream;

  @override
  Stream<NuxieAppAction> get appActions => _appActions.stream;

  @override
  Stream<WebClaimRedemptionResult> get webClaimRedemptions =>
      _webClaims.stream;

  @override
  Stream<NuxiePurchaseRequest> get purchaseRequests => _purchases.stream;

  @override
  Stream<NuxieRestoreRequest> get restoreRequests => _restores.stream;

  @override
  Future<NuxieVersions> configure({
    required String session,
    required String apiKey,
    required NuxieConfiguration options,
    required bool usingPurchaseController,
    required String wrapperVersion,
  }) async {
    final result = await _hostApi.configure(
      toConfigureRequest(
        apiKey: apiKey,
        wrapperVersion: wrapperVersion,
        usingPurchaseController: usingPurchaseController,
        options: options,
        session: session,
      ),
    );
    return NuxieVersions(
      wrapper: wrapperVersion,
      native: result.nativeVersion,
      contract: result.contract,
    );
  }

  @override
  Future<RestoreResult> restorePurchases() async =>
      fromRestoreResult(await _hostApi.restorePurchases());

  @override
  Future<void> shutdown() => _hostApi.shutdown();

  @override
  Future<void> identify(
    String distinctId, {
    Map<String, Object?>? userProperties,
    Map<String, Object?>? userPropertiesSetOnce,
  }) {
    return _hostApi.identify(distinctId, userProperties, userPropertiesSetOnce);
  }

  @override
  Future<void> reset() => _hostApi.reset();

  @override
  Future<String> getDistinctId() => _hostApi.getDistinctId();

  @override
  Future<String> getAnonymousId() => _hostApi.getAnonymousId();

  @override
  Future<bool> getIsIdentified() => _hostApi.getIsIdentified();

  @override
  Future<void> trigger(String event, {Map<String, Object?>? properties}) {
    return _hostApi.trigger(event, properties);
  }

  @override
  Future<void> dismiss() => _hostApi.dismiss();

  @override
  Future<bool> navigate(String url) => _hostApi.navigate(url);

  @override
  Future<bool> canHandleWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) => _hostApi.canHandleWebClaimUrl(url, claimQueryParameter);

  @override
  Future<WebClaimRedemptionResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  }) async {
    final result = await _hostApi.handleDeepLink(url, claimQueryParameter);
    return result == null ? null : fromWebClaimRedemptionResult(result);
  }

  @override
  Future<WebClaimRedemptionResult?> handleIntent({
    String? claimQueryParameter,
  }) async {
    final result = await _hostApi.handleIntent(claimQueryParameter);
    return result == null ? null : fromWebClaimRedemptionResult(result);
  }

  @override
  Future<WebClaimRedemptionResult> redeemWebClaim(String token) async =>
      fromWebClaimRedemptionResult(await _hostApi.redeemWebClaim(token));

  @override
  Future<WebBreakoutSession> prepareWebBreakout(
    WebBreakoutRequest request,
  ) async => fromWebBreakoutSession(
    await _hostApi.prepareWebBreakout(toWebBreakoutRequest(request)),
  );

  @override
  Future<void> openWebBreakout(WebBreakoutSession session) =>
      _hostApi.openWebBreakout(toWebBreakoutSession(session));

  @override
  Future<WebBreakoutSession> startWebBreakout(
    WebBreakoutRequest request,
  ) async => fromWebBreakoutSession(
    await _hostApi.startWebBreakout(toWebBreakoutRequest(request)),
  );

  @override
  Future<FeatureAccess> hasFeature(
    String featureId, {
    int requiredBalance = 1,
    bool refresh = false,
  }) async {
    return fromFeatureAccess(
      await _hostApi.hasFeature(featureId, requiredBalance, refresh),
    );
  }

  @override
  Future<SpendResult> spendFeature(
    String featureId, {
    int amount = 1,
    String? operation,
  }) async {
    return fromSpendResult(
      await _hostApi.spendFeature(featureId, amount, operation),
    );
  }

  @override
  Future<Map<String, FeatureAccess>> refreshFeatures() async {
    return fromFeatureMap(await _hostApi.refreshFeatures());
  }

  @override
  Future<void> completePurchase(String requestId, PurchaseResult result) {
    return _hostApi.completePurchase(requestId, toPurchaseResult(result));
  }

  @override
  Future<void> completeRestore(String requestId, RestoreResult result) {
    return _hostApi.completeRestore(requestId, toRestoreResult(result));
  }
}

class _NuxieFlutterCallbacks extends PNuxieFlutterApi {
  _NuxieFlutterCallbacks({
    required this.onFeatureSnapshotCallback,
    required this.onFeatureError,
    required this.onAppActionCallback,
    required this.onWebClaimRedeemedCallback,
    required this.onPurchaseRequestCallback,
    required this.onRestoreRequestCallback,
  });

  final void Function(NativeFeatureSnapshot) onFeatureSnapshotCallback;
  final void Function(Object, StackTrace) onFeatureError;
  final void Function(NuxieAppAction) onAppActionCallback;
  final void Function(WebClaimRedemptionResult) onWebClaimRedeemedCallback;
  final void Function(NuxiePurchaseRequest) onPurchaseRequestCallback;
  final void Function(NuxieRestoreRequest) onRestoreRequestCallback;

  @override
  void onFeatureSnapshot(PFeatureSnapshot event) {
    try {
      onFeatureSnapshotCallback(fromFeatureSnapshot(event));
    } catch (error, stack) {
      onFeatureError(error, stack);
    }
  }

  @override
  void onAppAction(PAppAction action) {
    onAppActionCallback(fromAppAction(action));
  }

  @override
  void onWebClaimRedeemed(PWebClaimRedemptionResult result) {
    onWebClaimRedeemedCallback(fromWebClaimRedemptionResult(result));
  }

  @override
  void onPurchaseRequest(PPurchaseRequest request) {
    onPurchaseRequestCallback(fromPurchaseRequest(request));
  }

  @override
  void onRestoreRequest(PRestoreRequest request) {
    onRestoreRequestCallback(fromRestoreRequest(request));
  }
}
