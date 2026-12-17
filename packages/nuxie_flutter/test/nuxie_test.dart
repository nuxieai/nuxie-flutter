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
  final actions = StreamController<NuxieAppAction>.broadcast(sync: true);
  final webClaims = StreamController<NativeWebClaimRedemption>.broadcast(
    sync: true,
  );
  final purchases = StreamController<NuxiePurchaseRequest>.broadcast(
    sync: true,
  );
  final restores = StreamController<NuxieRestoreRequest>.broadcast(sync: true);
  final completion = Completer<void>();
  int setupCount = 0;
  int shutdownCount = 0;
  int contract = 3;
  String session = '';
  PurchaseResult? purchaseResult;
  bool failSetup = false;
  bool failWebClaim = false;
  final commands = <String>[];

  @override
  Stream<NativeFeatureSnapshot> get featureSnapshots => snapshots.stream;
  @override
  Stream<NuxieAppAction> get appActions => actions.stream;
  @override
  Stream<NativeWebClaimRedemption> get webClaimRedemptions => webClaims.stream;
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
      native: '0.11.0',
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

  @override
  Future<WebClaimRedemptionResult?> handleDeepLink(
    String url, {
    String? claimQueryParameter,
  }) async {
    commands.add('handleDeepLink:$url/${claimQueryParameter ?? ''}');
    if (!url.contains('/r/')) return null;
    return WebClaimRedemptionResult(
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
    );
  }

  @override
  Future<WebClaimRedemptionResult?> handleIntent({
    String? claimQueryParameter,
  }) async {
    commands.add('handleIntent:${claimQueryParameter ?? ''}');
    return null;
  }

  @override
  Future<WebClaimRedemptionResult> redeemWebClaim(String token) async {
    commands.add('redeemWebClaim:$token');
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
      kind: 'breakout_return',
      breakoutId: 'brk_123',
    );
  }

  @override
  Future<WebBreakoutSession> prepareWebBreakout(
    WebBreakoutRequest request,
  ) async {
    commands.add('prepareWebBreakout:${request.experienceId}/${request.productId}');
    return const WebBreakoutSession(
      breakoutId: 'brk_123',
      entryUrl: 'https://demo.nuxie.app/b/brk_123',
      expiresAtMs: 1800000600000,
    );
  }

  @override
  Future<void> openWebBreakout(WebBreakoutSession session) async {
    commands.add('openWebBreakout:${session.breakoutId}');
  }

  @override
  Future<WebBreakoutSession> startWebBreakout(
    WebBreakoutRequest request,
  ) async {
    commands.add('startWebBreakout:${request.experienceId}/${request.productId}');
    return const WebBreakoutSession(
      breakoutId: 'brk_456',
      entryUrl: 'https://demo.nuxie.app/b/brk_456',
      expiresAtMs: 1800000900000,
    );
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
      expect(client.versions.wrapper, '0.11.0');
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
    platform.contract = 3;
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

  test('supports Web Funnel & Breakout APIs and translates WebFunnelException', () async {
    // Works before configure()
    expect(
      await client.canHandleWebClaimUrl('https://demo.nuxie.app/r/tok_123'),
      isTrue,
    );
    expect(await client.canHandleWebClaimUrl('   '), isFalse);

    await client.configure(
      const NuxieConfiguration(
        apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
        webCheckoutRouting: WebCheckoutRouting.preferWebBreakout,
      ),
    );

    final received = <WebClaimRedemptionResult>[];
    final sub = client.webClaimRedemptions.listen(received.add);
    addTearDown(sub.cancel);

    expect(await client.handleDeepLink('https://demo.nuxie.app/home'), isNull);
    final redeemed = await client.handleDeepLink('https://demo.nuxie.app/r/tok_abc');
    expect(redeemed?.status, 'redeemed');
    expect(redeemed?.isBreakoutReturn, isFalse);
    expect(redeemed?.webContext?.quizAnswers['goal'], 'focus');

    expect(await client.handleIntent(claimQueryParameter: 'claim'), isNull);

    final breakoutReturn = await client.redeemWebClaim('tok_brk');
    expect(breakoutReturn.isBreakoutReturn, isTrue);
    expect(breakoutReturn.breakoutId, 'brk_123');
    platform.emit(1, 2);
    // Stale session and stale identity generation are filtered out.
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: 'stale-session',
        identityGeneration: 2,
        value: breakoutReturn,
      ),
    );
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: platform.session,
        identityGeneration: 1,
        value: breakoutReturn,
      ),
    );
    platform.webClaims.add(
      NativeWebClaimRedemption(
        session: platform.session,
        identityGeneration: 2,
        value: breakoutReturn,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(received.single.breakoutId, 'brk_123');

    final prepared = await client.prepareWebBreakout(
      WebBreakoutRequest(
        experienceId: 'exp_paywall',
        productId: 'price_yearly',
        screenState: const {'plan': 'yearly', 'annual': true},
      ),
    );
    expect(prepared.breakoutId, 'brk_123');
    await client.openWebBreakout(prepared);
    final started = await client.startWebBreakout(
      WebBreakoutRequest(experienceId: 'exp_paywall', productId: 'price_yearly'),
    );
    expect(started.breakoutId, 'brk_456');

    platform.failWebClaim = true;
    await expectLater(
      client.redeemWebClaim('tok_expired'),
      throwsA(
        isA<WebFunnelException>()
            .having((e) => e.code, 'code', 'claim_expired')
            .having((e) => e.statusCode, 'statusCode', 410)
            .having((e) => e.manageUrl, 'manageUrl', 'https://demo.nuxie.app/manage')
            .having((e) => e.retryAfterMs, 'retryAfterMs', 2500)
            .having((e) => e.isRetryable, 'isRetryable', isFalse),
      ),
    );
  });
}
