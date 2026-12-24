import 'dart:async';
import 'dart:convert';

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
  final StreamController<NativePreviewSessionState> _previewStates =
      StreamController<NativePreviewSessionState>.broadcast();
  final StreamController<NuxieAppAction> _appActions =
      StreamController<NuxieAppAction>.broadcast();
  final StreamController<NativeWebClaimRedemption> _webClaims =
      StreamController<NativeWebClaimRedemption>.broadcast();
  final StreamController<NativeWebClaimFailure> _webClaimFailures =
      StreamController<NativeWebClaimFailure>.broadcast();
  final StreamController<NuxiePurchaseRequest> _purchases =
      StreamController<NuxiePurchaseRequest>.broadcast();
  final StreamController<NuxieRestoreRequest> _restores =
      StreamController<NuxieRestoreRequest>.broadcast();
  final StreamController<NuxOutcomeEvent> _nuxOutcomes =
      StreamController<NuxOutcomeEvent>.broadcast();
  final StreamController<NuxExternCallEvent> _nuxExternCalls =
      StreamController<NuxExternCallEvent>.broadcast();
  final StreamController<NuxStoreRequestEvent> _nuxStoreRequests =
      StreamController<NuxStoreRequestEvent>.broadcast();
  final StreamController<NuxIntrinsicSizeEvent> _nuxIntrinsicSizes =
      StreamController<NuxIntrinsicSizeEvent>.broadcast();

  late final _NuxieFlutterCallbacks _callbacks = _NuxieFlutterCallbacks(
    onFeatureSnapshotCallback: _featureSnapshots.add,
    onFeatureError: _featureSnapshots.addError,
    onPreviewSessionStateCallback: _previewStates.add,
    onAppActionCallback: _appActions.add,
    onWebClaimRedeemedCallback: _webClaims.add,
    onWebClaimFailedCallback: _webClaimFailures.add,
    onPurchaseRequestCallback: _purchases.add,
    onRestoreRequestCallback: _restores.add,
    onNuxOutcomeCallback: _nuxOutcomes.add,
    onNuxExternCallCallback: _nuxExternCalls.add,
    onNuxStoreRequestCallback: _nuxStoreRequests.add,
    onNuxIntrinsicSizeCallback: _nuxIntrinsicSizes.add,
  );

  @override
  Stream<NativeFeatureSnapshot> get featureSnapshots =>
      _featureSnapshots.stream;

  @override
  Stream<NativePreviewSessionState> get previewSessionStates =>
      _previewStates.stream;

  @override
  Stream<NuxieAppAction> get appActions => _appActions.stream;

  @override
  Stream<NativeWebClaimRedemption> get webClaimRedemptions => _webClaims.stream;

  @override
  Stream<NativeWebClaimFailure> get webClaimFailures =>
      _webClaimFailures.stream;

  @override
  Stream<NuxiePurchaseRequest> get purchaseRequests => _purchases.stream;

  @override
  Stream<NuxieRestoreRequest> get restoreRequests => _restores.stream;

  @override
  Stream<NuxOutcomeEvent> get nuxOutcomes => _nuxOutcomes.stream;

  @override
  Stream<NuxExternCallEvent> get nuxExternCalls => _nuxExternCalls.stream;

  @override
  Stream<NuxStoreRequestEvent> get nuxStoreRequests => _nuxStoreRequests.stream;

  @override
  Stream<NuxIntrinsicSizeEvent> get nuxIntrinsicSizes =>
      _nuxIntrinsicSizes.stream;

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
  Future<bool> canHandlePreviewUrl(String url) =>
      _hostApi.canHandlePreviewUrl(url);

  @override
  Future<NuxieDeepLinkResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  }) async {
    final result = await _hostApi.handleDeepLink(url, claimQueryParameter);
    return result == null ? null : fromDeepLinkResult(result);
  }

  @override
  Future<NuxieDeepLinkResult?> handleIntent({
    String? claimQueryParameter,
  }) async {
    final result = await _hostApi.handleIntent(claimQueryParameter);
    return result == null ? null : fromDeepLinkResult(result);
  }

  @override
  Future<PreviewSession> startPreviewSession(
    String token, {
    String? deviceName,
  }) async => fromPreviewSession(
    await _hostApi.startPreviewSession(token, deviceName),
  );

  @override
  Future<PreviewSession> resetPreviewSession({bool resetClock = true}) async =>
      fromPreviewSession(await _hostApi.resetPreviewSession(resetClock));

  @override
  Future<void> exitPreviewSession() => _hostApi.exitPreviewSession();

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) async => fromWebClaimRedemptionResult(
    await _hostApi.redeemWebClaimUrl(url, claimQueryParameter),
  );

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimToken(String token) async =>
      fromWebClaimRedemptionResult(await _hostApi.redeemWebClaimToken(token));

  @override
  Future<WebSession> prepareWebSession(WebSessionRequest request) async =>
      fromWebSession(
        await _hostApi.prepareWebSession(toWebSessionRequest(request)),
      );

  @override
  Future<void> openWebSession(WebSession session) =>
      _hostApi.openWebSession(toWebSession(session));

  @override
  Future<WebSession> openWebSessionFromRequest(
    WebSessionRequest request,
  ) async => fromWebSession(
    await _hostApi.openWebSessionFromRequest(toWebSessionRequest(request)),
  );

  @override
  Future<WebSessionStatus> getWebSessionStatus(String sessionId) async =>
      fromWebSessionStatus(await _hostApi.getWebSessionStatus(sessionId));

  @override
  Future<void> reconcilePendingWebSession() =>
      _hostApi.reconcilePendingWebSession();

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

  @override
  Future<void> nuxPreload(NuxSource source) {
    return _hostApi.nuxPreload(jsonEncode(source.toWireJson()));
  }

  @override
  Future<void> nuxPresent(NuxSessionStartPayload payload) {
    return _hostApi.nuxPresent(payload.toWireJsonString());
  }

  @override
  Future<void> nuxUpdateResources(
    String sessionId,
    Map<String, NuxValue> resources,
  ) {
    return _hostApi.nuxUpdateResources(sessionId, encodeNuxValueMap(resources));
  }

  @override
  Future<void> nuxSetColorScheme(
    String sessionId,
    NuxColorSchemeMode colorScheme,
  ) {
    return _hostApi.nuxSetColorScheme(sessionId, colorScheme.wireValue);
  }

  @override
  Future<void> nuxUpdateHandlers(
    String sessionId, {
    required List<NuxExternKey> sendKeys,
    required List<NuxExternKey> sourceKeys,
    required bool useDefaultAppAdapter,
    required String storeMode,
  }) {
    return _hostApi.nuxUpdateHandlers(
      sessionId,
      [for (final key in sendKeys) toPigeonExternKey(key)],
      [for (final key in sourceKeys) toPigeonExternKey(key)],
      useDefaultAppAdapter,
      storeMode,
    );
  }

  @override
  Future<void> nuxDismiss(String sessionId, {String? reason}) {
    return _hostApi.nuxDismiss(sessionId, reason);
  }

  @override
  Future<bool> nuxHandleBackPress(String sessionId) {
    return _hostApi.nuxHandleBackPress(sessionId);
  }

  @override
  Future<void> nuxDisposeView(String sessionId) {
    return _hostApi.nuxDisposeView(sessionId);
  }

  @override
  Future<void> completeNuxExternCall(String requestId, NuxCallResult result) {
    return _hostApi.completeNuxExternCall(
      requestId,
      toPigeonExternResult(result),
    );
  }

  @override
  Future<void> completeNuxStoreProduct(
    String requestId,
    NuxStoreProductResult result,
  ) {
    return _hostApi.completeNuxStoreProduct(
      requestId,
      toPigeonStoreProductResponse(result),
    );
  }

  @override
  Future<void> completeNuxStoreHas(String requestId, NuxStoreHasResult result) {
    return _hostApi.completeNuxStoreHas(
      requestId,
      toPigeonStoreHasResponse(result),
    );
  }

  @override
  Future<void> completeNuxStoreStatus(
    String requestId,
    NuxStorePurchaseStatus status,
  ) {
    return _hostApi.completeNuxStoreStatus(requestId, status.wireValue);
  }
}

class _NuxieFlutterCallbacks extends PNuxieFlutterApi {
  _NuxieFlutterCallbacks({
    required this.onFeatureSnapshotCallback,
    required this.onFeatureError,
    required this.onPreviewSessionStateCallback,
    required this.onAppActionCallback,
    required this.onWebClaimRedeemedCallback,
    required this.onWebClaimFailedCallback,
    required this.onPurchaseRequestCallback,
    required this.onRestoreRequestCallback,
    required this.onNuxOutcomeCallback,
    required this.onNuxExternCallCallback,
    required this.onNuxStoreRequestCallback,
    required this.onNuxIntrinsicSizeCallback,
  });

  final void Function(NativeFeatureSnapshot) onFeatureSnapshotCallback;
  final void Function(Object, StackTrace) onFeatureError;
  final void Function(NativePreviewSessionState) onPreviewSessionStateCallback;
  final void Function(NuxieAppAction) onAppActionCallback;
  final void Function(NativeWebClaimRedemption) onWebClaimRedeemedCallback;
  final void Function(NativeWebClaimFailure) onWebClaimFailedCallback;
  final void Function(NuxiePurchaseRequest) onPurchaseRequestCallback;
  final void Function(NuxieRestoreRequest) onRestoreRequestCallback;
  final void Function(NuxOutcomeEvent) onNuxOutcomeCallback;
  final void Function(NuxExternCallEvent) onNuxExternCallCallback;
  final void Function(NuxStoreRequestEvent) onNuxStoreRequestCallback;
  final void Function(NuxIntrinsicSizeEvent) onNuxIntrinsicSizeCallback;

  @override
  void onFeatureSnapshot(PFeatureSnapshot event) {
    try {
      onFeatureSnapshotCallback(fromFeatureSnapshot(event));
    } catch (error, stack) {
      onFeatureError(error, stack);
    }
  }

  @override
  void onPreviewSessionState(PPreviewSessionStateEvent event) {
    onPreviewSessionStateCallback(fromPreviewSessionStateEvent(event));
  }

  @override
  void onAppAction(PAppAction action) {
    onAppActionCallback(fromAppAction(action));
  }

  @override
  void onWebClaimRedeemed(PWebClaimRedemptionEvent event) {
    onWebClaimRedeemedCallback(fromWebClaimRedemptionEvent(event));
  }

  @override
  void onWebClaimFailed(PWebClaimFailureEvent event) {
    onWebClaimFailedCallback(fromWebClaimFailureEvent(event));
  }

  @override
  void onPurchaseRequest(PPurchaseRequest request) {
    onPurchaseRequestCallback(fromPurchaseRequest(request));
  }

  @override
  void onRestoreRequest(PRestoreRequest request) {
    onRestoreRequestCallback(fromRestoreRequest(request));
  }

  @override
  void onNuxOutcome(PNuxOutcomeEvent event) {
    onNuxOutcomeCallback(fromNuxOutcomeEvent(event));
  }

  @override
  void onNuxExternCall(PNuxExternCallRequest request) {
    onNuxExternCallCallback(fromNuxExternCallRequest(request));
  }

  @override
  void onNuxStoreRequest(PNuxStoreRequest request) {
    onNuxStoreRequestCallback(fromNuxStoreRequest(request));
  }

  @override
  void onNuxIntrinsicSize(PNuxIntrinsicSizeEvent event) {
    onNuxIntrinsicSizeCallback(fromNuxIntrinsicSizeEvent(event));
  }
}
