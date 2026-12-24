import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter/nuxie_flutter.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

const configuration = NuxieConfiguration(
  apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
);

class FakePlatform extends NuxieFlutterPlatform {
  final snapshots = StreamController<NativeFeatureSnapshot>.broadcast(
    sync: true,
  );
  final previewStates = StreamController<NativePreviewSessionState>.broadcast(
    sync: true,
  );
  final actions = StreamController<NuxieAppAction>.broadcast(sync: true);
  final webClaims = StreamController<NativeWebClaimRedemption>.broadcast(
    sync: true,
  );
  final webFailures = StreamController<NativeWebClaimFailure>.broadcast(
    sync: true,
  );
  final purchases = StreamController<NuxiePurchaseRequest>.broadcast(
    sync: true,
  );
  final restores = StreamController<NuxieRestoreRequest>.broadcast(sync: true);
  final completion = Completer<void>();
  int setupCount = 0;
  int shutdownCount = 0;
  int contract = 5;
  String session = '';
  PurchaseResult? purchaseResult;
  bool failSetup = false;
  bool failWebClaim = false;
  final commands = <String>[];

  @override
  Stream<NativeFeatureSnapshot> get featureSnapshots => snapshots.stream;
  @override
  Stream<NativePreviewSessionState> get previewSessionStates =>
      previewStates.stream;
  @override
  Stream<NuxieAppAction> get appActions => actions.stream;
  @override
  Stream<NativeWebClaimRedemption> get webClaimRedemptions => webClaims.stream;
  @override
  Stream<NativeWebClaimFailure> get webClaimFailures => webFailures.stream;
  @override
  Stream<NuxiePurchaseRequest> get purchaseRequests => purchases.stream;
  @override
  Stream<NuxieRestoreRequest> get restoreRequests => restores.stream;

  @override
  Future<NuxieVersions> configure({
    required String apiKey,
    required String session,
    required NuxieConfiguration options,
    required bool usingPurchaseController,
    required String wrapperVersion,
  }) async {
    this.session = session;
    setupCount++;
    if (failSetup) throw StateError('setup failed');
    actions.add(
      NuxieAppAction(
        name: 'startup_action',
        experience: const ExperienceRef(experienceId: 'exp-1'),
      ),
    );
    if (usingPurchaseController) {
      purchases.add(
        const NuxiePurchaseRequest(
          requestId: 'purchase',
          platform: 'ios',
          productId: 'pro',
          storeProductId: 'pro.monthly',
          timestampMs: 1,
        ),
      );
      await completion.future;
    }
    return NuxieVersions(
      wrapper: wrapperVersion,
      native: '0.15.0',
      contract: contract,
    );
  }

  void emit(
    int revision,
    int generation, {
    String? session,
    int balance = 5,
  }) => snapshots.add(
    NativeFeatureSnapshot(
      session: session ?? this.session,
      identityGeneration: generation,
      revision: revision,
      value: NuxieFeatureSnapshot(
        state: FeatureState.ready,
        all: {
          'credits': FeatureAccess(
            featureId: 'credits',
            allowed: true,
            isMetered: true,
            unlimited: false,
            balance: balance,
          ),
        },
      ),
    ),
  );

  @override
  Future<void> completePurchase(String requestId, PurchaseResult result) async {
    purchaseResult = result;
    completion.complete();
  }

  @override
  Future<void> shutdown() async {
    shutdownCount++;
  }

  @override
  Future<bool> navigate(String url) async {
    commands.add('navigate:$url');
    return true;
  }

  @override
  Future<bool> canHandleWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) async {
    commands.add('canHandleWebClaimUrl:$url/${claimQueryParameter ?? ''}');
    return url.contains('/r/') || url.contains('claim=');
  }

  PreviewSession _samplePreviewSession({
    int stateGeneration = 1,
    int clockOffsetSecs = 0,
    String? deviceName = 'iPhone 16 Pro',
  }) => PreviewSession(
    sessionId: 'ps_123',
    targetKind: PreviewTargetKind.draft,
    draftId: 'draft_1',
    draftName: 'Onboarding Refresh',
    draftSlug: 'onboarding-refresh',
    pinMode: PreviewPinMode.followHead,
    buildId: 'build_1',
    stateGeneration: stateGeneration,
    clockOffsetSecs: clockOffsetSecs,
    expiresAtMs: 1800003600000,
    initialExperienceId: 'exp_welcome',
    pushSeq: 0,
    deviceName: deviceName,
    namespace: 'ps:ps_123_g$stateGeneration',
  );

  @override
  Future<bool> canHandlePreviewUrl(String url) async {
    commands.add('canHandlePreviewUrl:$url');
    return url.contains('nuxie-preview') || url.contains('nuxie_preview_token=');
  }

  @override
  Future<NuxieDeepLinkResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  }) async {
    commands.add('handleDeepLink:$url/${claimQueryParameter ?? ''}');
    if (url.contains('nuxie-preview') || url.contains('nuxie_preview_token=')) {
      return NuxieDeepLinkResult.preview(_samplePreviewSession());
    }
    if (!url.contains('/r/')) return null;
    return NuxieDeepLinkResult.webClaim(
      WebClaimRedemptionResult(
        status: 'redeemed',
        outcome: 'folded_web_person',
        kind: 'web_claim',
        personId: 'person_1',
        verifiedEmail: 'alice@example.com',
        stripeCustomerId: 'cus_123',
        entitlements: const {'pro': true},
        features: const {
          'pro': WebClaimFeatureAccess(active: true, unlimited: true),
        },
        webContext: WebClaimContext(
          experienceId: 'exp_1',
          productId: 'prod_yearly',
          quizAnswers: const {'goal': 'focus', 'streak': 7},
          attribution: const {'utm_source': 'meta'},
        ),
      ),
    );
  }

  @override
  Future<NuxieDeepLinkResult?> handleIntent({
    String? claimQueryParameter,
  }) async {
    commands.add('handleIntent:${claimQueryParameter ?? ''}');
    return null;
  }

  @override
  Future<PreviewSession> startPreviewSession(
    String token, {
    String? deviceName,
  }) async {
    commands.add('startPreviewSession:$token/${deviceName ?? ''}');
    return _samplePreviewSession(deviceName: deviceName ?? 'iPhone 16 Pro');
  }

  @override
  Future<PreviewSession> resetPreviewSession({bool resetClock = true}) async {
    commands.add('resetPreviewSession:$resetClock');
    return _samplePreviewSession(
      stateGeneration: 2,
      clockOffsetSecs: resetClock ? 0 : 86400,
    );
  }

  @override
  Future<void> exitPreviewSession() async {
    commands.add('exitPreviewSession');
  }

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) async {
    commands.add('redeemWebClaimUrl:$url/${claimQueryParameter ?? ''}');
    if (failWebClaim) {
      throw PlatformException(
        code: 'invalid_url',
        message: 'URL does not carry a valid web claim token.',
        details: const {
          'isWebFunnelError': true,
          'code': 'invalid_url',
          'message': 'URL does not carry a valid web claim token.',
          'isRetryable': false,
        },
      );
    }
    return WebClaimRedemptionResult(
      status: 'redeemed',
      outcome: 'same_person',
      kind: 'web_claim',
      personId: 'person_2',
    );
  }

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimToken(String token) async {
    commands.add('redeemWebClaimToken:$token');
    if (failWebClaim) {
      throw PlatformException(
        code: 'claim_expired',
        message: 'Claim expired',
        details: const {
          'isWebFunnelError': true,
          'code': 'claim_expired',
          'message': 'Claim expired',
          'statusCode': 410,
          'manageUrl': 'https://demo.nuxie.app/manage',
          'retryAfterMs': 2500,
          'isRetryable': false,
        },
      );
    }
    return WebClaimRedemptionResult(
      status: 'redeemed',
      outcome: 'same_person',
      kind: 'web_session_return',
      sessionId: 'wss_123',
      authoredExperienceId: 'auth_exp_1',
      returnRoute: 'welcome',
      returnMode: WebReturnMode.replace,
      persistedState: const {'step': 'done'},
    );
  }

  @override
  Future<WebSession> prepareWebSession(WebSessionRequest request) async {
    commands.add(
      'prepareWebSession:${request.authoredExperienceId ?? request.experienceId}/${request.targetRoute ?? request.productId}',
    );
    return const WebSession(
      sessionId: 'wss_123',
      sessionUrl: 'https://demo.nuxie.app/s/wss_123',
      expiresAtMs: 1800000600000,
      precreatedStripeSessionId: 'cs_123',
    );
  }

  @override
  Future<void> openWebSession(WebSession session) async {
    commands.add('openWebSession:${session.sessionId}');
  }

  @override
  Future<WebSession> openWebSessionFromRequest(
    WebSessionRequest request,
  ) async {
    commands.add(
      'openWebSessionFromRequest:${request.authoredExperienceId ?? request.experienceId}/${request.targetRoute ?? request.productId}',
    );
    return const WebSession(
      sessionId: 'wss_456',
      sessionUrl: 'https://demo.nuxie.app/s/wss_456',
      expiresAtMs: 1800000900000,
    );
  }

  @override
  Future<WebSessionStatus> getWebSessionStatus(String sessionId) async {
    commands.add('getWebSessionStatus:$sessionId');
    return WebSessionStatus(
      sessionId: sessionId,
      status: WebSessionLifecycleStatus.completed,
      authoredExperienceId: 'auth_exp_1',
      targetRoute: 'checkout',
      returnRoute: 'welcome',
      returnMode: WebReturnMode.push,
      persistedState: const {'completed': true},
      claimToken: 'tok_status',
      completedAtMs: 1800000100000,
      expiresAtMs: 1800000600000,
    );
  }

  @override
  Future<void> reconcilePendingWebSession() async {
    commands.add('reconcilePendingWebSession');
  }

  @override
  Future<FeatureAccess> hasFeature(
    String featureId, {
    int requiredBalance = 1,
    bool refresh = false,
  }) async {
    commands.add('has:$featureId/$requiredBalance/$refresh');
    return FeatureAccess(
      featureId: featureId,
      allowed: true,
      isMetered: true,
      unlimited: false,
      balance: 10,
    );
  }

  @override
  Future<SpendResult> spendFeature(
    String featureId, {
    int amount = 1,
    String? operation,
  }) async {
    commands.add('spend:$featureId/$amount/$operation');
    return SpendResult(
      featureId: featureId,
      operation: operation ?? 'generated-op',
      amount: amount,
      spent: true,
      balance: 0,
      unlimited: false,
    );
  }

  @override
  Future<Map<String, FeatureAccess>> refreshFeatures() async {
    commands.add('refresh');
    return {
      'pro': const FeatureAccess(featureId: 'pro', allowed: true),
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class Controller implements NuxiePurchaseController {
  @override
  Future<PurchaseResult> purchase(NuxieStoreProduct product) async {
    expect(product.storeProductId, 'pro.monthly');
    return const PurchaseResult.purchased();
  }

  @override
  Future<RestoreResult> restorePurchases() async =>
      const RestoreResult.noPurchases();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePlatform platform;
  final client = Nuxie.instance;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    platform = FakePlatform();
    NuxieFlutterPlatform.instance = platform;
  });
  tearDown(() async {
    await client.shutdown();
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'startup delivery and concurrent configure share one connection',
    () async {
      final received = <String>[];
      final subscription = client.appActions.listen(
        (action) => received.add(action.name),
      );
      await Future.wait([
        client.configure(configuration),
        client.configure(configuration),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(platform.setupCount, 1);
      expect(client.versions.wrapper, '0.15.0');
      expect(received, ['startup_action']);
      await subscription.cancel();
    },
  );

  test('incompatible contract rolls back native setup before retry', () async {
    platform.contract = 99;
    await expectLater(
      client.configure(configuration),
      throwsA(isA<NuxieException>()),
    );
    expect(client.isConfigured, isFalse);
    expect(platform.shutdownCount, 1);
    platform.contract = 5;
    await client.configure(configuration);
    expect(client.isConfigured, isTrue);
  });

  test('purchase controller is active before native setup completes', () async {
    await client.configure(
      NuxieConfiguration(
        apiKeys: configuration.apiKeys,
        billing: NuxieBilling.external(Controller()),
      ),
    );
    expect(platform.purchaseResult?.type, PurchaseResultType.purchased);
  });

  test('a different configuration fails without changing ownership', () async {
    await client.configure(configuration);
    await expectLater(
      client.configure(
        const NuxieConfiguration(
          apiKeys: NuxieApiKeys(ios: 'different', android: 'android'),
        ),
      ),
      throwsA(isA<NuxieException>()),
    );
    expect(platform.setupCount, 1);
  });

  test('failed setup can be retried explicitly', () async {
    platform.failSetup = true;
    await expectLater(client.configure(configuration), throwsStateError);
    platform.failSetup = false;
    await client.configure(configuration);
    expect(client.isConfigured, true);
    expect(platform.setupCount, 2);
  });

  test('old session, identity and revision cannot overwrite access', () async {
    await client.configure(configuration);
    platform.emit(3, 2);
    platform.emit(2, 2, balance: 8);
    platform.emit(4, 1, balance: 9);
    platform.emit(5, 3, session: 'dead', balance: 10);
    expect(client.features.value['credits']?.balance, 5);
    await client.shutdown();
    expect(client.features.value.state, FeatureState.unknown);
    await client.configure(configuration);
    platform.emit(1, 0, balance: 15);
    expect(client.features.value['credits']?.balance, 15);
  });

  test('forwards Sync feature queries, spends, refresh, and navigate', () async {
    await client.configure(configuration);
    final access = await client.hasFeature(
      'credits',
      requiredBalance: 2,
      refresh: true,
    );
    expect(access.allowed, isTrue);
    final spend = await client.spendFeature(
      'credits',
      amount: 1,
      operation: 'export-1',
    );
    expect(spend.spent, isTrue);
    expect(spend.balance, 0);
    expect(spend.operation, 'export-1');
    final refreshed = await client.refreshFeatures();
    expect(refreshed['pro']?.allowed, isTrue);
    expect(await client.navigate('myapp://paywall'), isTrue);
    expect(platform.commands, [
      'has:credits/2/true',
      'spend:credits/1/export-1',
      'refresh',
      'navigate:myapp://paywall',
    ]);
  });

  test('rejects reserved events, invalid integers, empty urls, and cyclic input', () async {
    await client.configure(configuration);
    await expectLater(client.trigger(r'$identify'), throwsArgumentError);
    await expectLater(
      client.hasFeature('credits', requiredBalance: 0),
      throwsArgumentError,
    );
    await expectLater(
      client.spendFeature('credits', amount: 0),
      throwsArgumentError,
    );
    await expectLater(
      client.spendFeature('credits', amount: 1, operation: '   '),
      throwsArgumentError,
    );
    await expectLater(client.navigate(' '), throwsArgumentError);
    final cyclic = <String, Object?>{};
    cyclic['self'] = cyclic;
    await expectLater(
      client.identify('customer', userProperties: cyclic),
      throwsArgumentError,
    );
    expect(platform.commands, isEmpty);
  });

  test('supports Web Funnel & Web Surface Session APIs and translates WebFunnelException', () async {
    // Works before configure()
    expect(
      await client.canHandleWebClaimUrl('https://demo.nuxie.app/r/tok_123'),
      isTrue,
    );
    expect(await client.canHandleWebClaimUrl('   '), isFalse);

    await client.configure(
      const NuxieConfiguration(
        apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
      ),
    );

    final received = <WebClaimRedemptionResult>[];
    final failures = <WebFunnelException>[];
    final sub = client.webClaimRedemptions.listen(received.add);
    final failSub = client.webClaimFailures.listen(failures.add);
    addTearDown(sub.cancel);
    addTearDown(failSub.cancel);

    expect(await client.handleDeepLink('https://demo.nuxie.app/home'), isNull);
    final redeemed = await client.handleDeepLink('https://demo.nuxie.app/r/tok_abc');
    expect(redeemed, isA<WebClaimDeepLinkResult>());
    final claim = (redeemed as WebClaimDeepLinkResult).webClaim;
    expect(claim.status, 'redeemed');
    expect(claim.isWebSessionReturn, isFalse);
    expect(claim.webContext?.quizAnswers['goal'], 'focus');

    expect(await client.handleIntent(claimQueryParameter: 'claim'), isNull);

    final redeemedFromUrl = await client.redeemWebClaimUrl(
      'https://demo.nuxie.app/r/tok_url',
    );
    expect(redeemedFromUrl.personId, 'person_2');

    final sessionReturn = await client.redeemWebClaimToken('tok_wss');
    expect(sessionReturn.isWebSessionReturn, isTrue);
    expect(sessionReturn.sessionId, 'wss_123');
    expect(sessionReturn.returnRoute, 'welcome');
    expect(sessionReturn.returnMode, WebReturnMode.replace);
    platform.emit(1, 2);
    // Stale session and stale identity generation are filtered out.
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: 'stale-session',
        identityGeneration: 2,
        value: sessionReturn,
      ),
    );
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: platform.session,
        identityGeneration: 1,
        value: sessionReturn,
      ),
    );
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: platform.session,
        identityGeneration: 2,
        value: sessionReturn,
      ),
    );
    const claimError = WebFunnelException(
      code: 'claim_expired',
      message: 'Claim expired',
      statusCode: 410,
      manageUrl: 'https://demo.nuxie.app/manage',
      retryAfterMs: 2500,
      isRetryable: false,
    );
    platform.webFailures.add(
      const NativeWebClaimFailure(
        session: 'stale-session',
        identityGeneration: 2,
        error: claimError,
      ),
    );
    platform.webFailures.add(
      NativeWebClaimFailure(
        session: platform.session,
        identityGeneration: 1,
        error: claimError,
      ),
    );
    platform.webFailures.add(
      NativeWebClaimFailure(
        session: platform.session,
        identityGeneration: 2,
        error: claimError,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(received.single.sessionId, 'wss_123');
    expect(failures.single.code, 'claim_expired');

    // Request validation rejects missing targetRoute+productId or targetRoute without experience ID.
    await expectLater(
      () => client.prepareWebSession(WebSessionRequest()),
      throwsArgumentError,
    );
    await expectLater(
      () => client.prepareWebSession(WebSessionRequest(targetRoute: 'checkout')),
      throwsArgumentError,
    );

    final prepared = await client.prepareWebSession(
      WebSessionRequest(
        authoredExperienceId: 'auth_exp_1',
        targetRoute: 'checkout',
        productId: 'price_yearly',
        persistedState: const {'plan': 'yearly', 'annual': true},
      ),
    );
    expect(prepared.sessionId, 'wss_123');
    expect(prepared.precreatedStripeSessionId, 'cs_123');
    await client.openWebSession(prepared);

    final opened = await client.openWebSessionFromRequest(
      WebSessionRequest(productId: 'price_yearly'),
    );
    expect(opened.sessionId, 'wss_456');

    final status = await client.getWebSessionStatus('wss_123');
    expect(status.status, WebSessionLifecycleStatus.completed);
    expect(status.returnRoute, 'welcome');
    expect(status.returnMode, WebReturnMode.push);
    expect(status.claimToken, 'tok_status');

    await client.reconcilePendingWebSession();
    expect(platform.commands, contains('reconcilePendingWebSession'));

    platform.failWebClaim = true;
    await expectLater(
      client.redeemWebClaimToken('tok_expired'),
      throwsA(
        isA<WebFunnelException>()
            .having((e) => e.code, 'code', 'claim_expired')
            .having((e) => e.statusCode, 'statusCode', 410)
            .having((e) => e.manageUrl, 'manageUrl', 'https://demo.nuxie.app/manage')
            .having((e) => e.retryAfterMs, 'retryAfterMs', 2500)
            .having((e) => e.isRetryable, 'isRetryable', isFalse),
      ),
    );
    await expectLater(
      client.redeemWebClaimUrl('https://demo.nuxie.app/no-token'),
      throwsA(
        isA<WebFunnelException>()
            .having((e) => e.code, 'code', 'invalid_url'),
      ),
    );
  });

  test('supports Host-App QR preview sessions, Uri app_links stream, and session-fenced previewSessionStream', () async {
    expect(
      await client.canHandlePreviewUrl(
        Uri.parse('https://acme.nuxie.app/nuxie-preview/plat_1#token=bs_123'),
      ),
      isTrue,
    );
    expect(await client.canHandlePreviewUrl('   '), isFalse);

    await client.configure(configuration);
    expect(client.previewSession.value, const PreviewSessionState.inactive());

    final states = <PreviewSessionState>[];
    final sub = client.previewSessionStream.listen(states.add);
    addTearDown(sub.cancel);

    // Proves 1-line app_links integration compiles and dispatches Uri directly:
    final uriLinks = StreamController<Uri>();
    final linkSub = uriLinks.stream.listen(client.handleDeepLink);
    addTearDown(() async {
      await linkSub.cancel();
      await uriLinks.close();
    });
    uriLinks.add(Uri.parse('stillwater://nuxie-preview?token=bs_app_links'));
    await Future<void>.delayed(Duration.zero);
    expect(client.previewSession.value, isA<PreviewSessionActive>());
    expect(
      platform.commands,
      contains('handleDeepLink:stillwater://nuxie-preview?token=bs_app_links/'),
    );

    final resetSession = await client.resetPreviewSession(resetClock: false);
    expect(resetSession.stateGeneration, 2);
    expect(resetSession.clockOffsetSecs, 86400);

    final started = await client.startPreviewSession(
      'bs_manual',
      deviceName: 'QA Phone',
    );
    expect(started.deviceName, 'QA Phone');

    // Stale native session event is ignored; current session ended event is delivered.
    platform.previewStates.add(
      const NativePreviewSessionState(
        session: 'stale-session',
        value: PreviewSessionState.ended(
          reason: 'revoked',
          message: 'Stale',
        ),
      ),
    );
    expect(client.previewSession.value, isA<PreviewSessionActive>());

    platform.previewStates.add(
      NativePreviewSessionState(
        session: platform.session,
        value: PreviewSessionState.ended(
          session: started,
          reason: 'draft_published',
          message: 'The previewed Draft has been published.',
        ),
      ),
    );
    expect(client.previewSession.value, isA<PreviewSessionEnded>());
    expect(
      (client.previewSession.value as PreviewSessionEnded).reason,
      'draft_published',
    );

    await client.exitPreviewSession();
    expect(client.previewSession.value, const PreviewSessionState.inactive());

    await Future<void>.delayed(Duration.zero);
    expect(states.length, 5);
    expect(states.last, const PreviewSessionState.inactive());

    await expectLater(
      () => client.startPreviewSession('   '),
      throwsArgumentError,
    );
    await expectLater(
      () => client.handleDeepLink(123),
      throwsArgumentError,
    );
  });

  test('buffers cold-start deep links before configure, rebases feature fencing across preview transitions, and preserves newer native preview events', () async {
    // Cold-start preview link delivered before configure() is preserved even if an unrelated app URL follows.
    expect(
      await client.handleDeepLink(
        Uri.parse('https://acme.nuxie.app/nuxie-preview/plat_1#token=bs_cold'),
      ),
      isNull,
    );
    expect(
      await client.handleDeepLink(Uri.parse('myapp://settings/profile')),
      isNull,
    );
    expect(platform.commands, isEmpty);

    await client.configure(configuration);
    await Future<void>.delayed(Duration.zero);
    expect(
      platform.commands,
      containsAllInOrder([
        'handleDeepLink:https://acme.nuxie.app/nuxie-preview/plat_1#token=bs_cold/',
        'handleDeepLink:myapp://settings/profile/',
      ]),
    );
    expect(client.previewSession.value, isA<PreviewSessionActive>());

    // Production/preview high-water marks rebase on preview runtime transitions.
    platform.emit(5, 3, balance: 99);
    expect(client.features.value['credits']?.balance, 99);

    // Transitioning to ended clears visible feature access immediately and suppresses subsequent feature snapshots while ended.
    platform.previewStates.add(
      NativePreviewSessionState(
        session: platform.session,
        value: PreviewSessionState.ended(
          session: client.previewSession.value.session,
          reason: 'expired',
          message: 'This preview session has expired.',
        ),
      ),
    );
    expect(client.features.value.state, FeatureState.unknown);
    expect(client.features.value.all, isEmpty);
    platform.emit(6, 3, balance: 99);
    expect(client.features.value.state, FeatureState.unknown);
    expect(client.features.value.all, isEmpty);

    // Exiting preview rebases fencing so lower identityGeneration/revision from Production is admitted.
    await client.exitPreviewSession();
    platform.emit(1, 1, balance: 7);
    expect(client.features.value['credits']?.balance, 7);

    // Command completion does not overwrite a newer native preview event emitted while in flight.
    final newerSession = PreviewSession(
      sessionId: 'ps_123',
      targetKind: PreviewTargetKind.draft,
      draftId: 'draft_1',
      draftName: 'Onboarding Refresh',
      draftSlug: 'onboarding-refresh',
      pinMode: PreviewPinMode.followHead,
      buildId: 'build_1',
      stateGeneration: 1,
      clockOffsetSecs: 0,
      expiresAtMs: 1800003600000,
      initialExperienceId: 'exp_welcome',
      lastPushedExperienceId: 'exp_pushed_live',
      pushSeq: 4,
      deviceName: 'QA Phone',
      namespace: 'ps:ps_123_g1',
    );
    final originalStart = platform.startPreviewSession;
    // Emit newer native state while startPreviewSession is executing.
    final customPlatform = _InFlightPreviewPlatform(
      base: platform,
      onStart: (session) {
        platform.previewStates.add(
          NativePreviewSessionState(
            session: session,
            value: PreviewSessionState.active(newerSession),
          ),
        );
      },
    );
    await client.shutdown();
    NuxieFlutterPlatform.instance = customPlatform;
    await client.configure(configuration);
    await client.startPreviewSession('bs_race');
    expect(client.previewSession.value.session?.pushSeq, 4);
    expect(
      client.previewSession.value.session?.lastPushedExperienceId,
      'exp_pushed_live',
    );
    expect(originalStart, isNotNull);
  });
}

class _InFlightPreviewPlatform extends FakePlatform {
  _InFlightPreviewPlatform({required this.base, required this.onStart});
  final FakePlatform base;
  final void Function(String session) onStart;

  @override
  Stream<NativePreviewSessionState> get previewSessionStates =>
      base.previewSessionStates;

  @override
  Future<PreviewSession> startPreviewSession(
    String token, {
    String? deviceName,
  }) async {
    final result = await super.startPreviewSession(
      token,
      deviceName: deviceName,
    );
    onStart(session);
    return result;
  }
}
