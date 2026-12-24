import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter/nuxie_flutter.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

class _FakeDxPlatform extends NuxieFlutterPlatform {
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
  final intrinsicSizes = StreamController<NuxIntrinsicSizeEvent>.broadcast(
    sync: true,
  );

  String session = '';
  String distinctId = 'user_42';
  bool failConfigure = false;
  bool failGetDistinctId = false;
  Completer<void>? configureGate;
  final disposedViews = <String>[];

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
  Stream<NuxIntrinsicSizeEvent> get nuxIntrinsicSizes => intrinsicSizes.stream;

  @override
  Future<NuxieVersions> configure({
    required String session,
    required String apiKey,
    required NuxieConfiguration options,
    required bool usingPurchaseController,
    required String wrapperVersion,
  }) async {
    this.session = session;
    final gate = configureGate;
    if (gate != null) {
      configureGate = null;
      await gate.future;
    }
    if (failConfigure) {
      throw PlatformException(
        code: 'invalidApiKey',
        message: 'API key rejected',
      );
    }
    return NuxieVersions(
      wrapper: wrapperVersion,
      native: '0.14.0',
      contract: 5,
    );
  }

  @override
  Future<String> getDistinctId() async {
    if (failGetDistinctId) {
      throw PlatformException(code: 'bridgeError', message: 'disconnected');
    }
    return distinctId;
  }

  @override
  Future<void> shutdown() async {}

  @override
  Future<void> nuxDisposeView(String sessionId) async {
    disposedViews.add(sessionId);
  }

  void emitReadyFeatures(Map<String, FeatureAccess> features, {int rev = 1}) {
    snapshots.add(
      NativeFeatureSnapshot(
        session: session,
        identityGeneration: 1,
        revision: rev,
        value: NuxieFeatureSnapshot(state: FeatureState.ready, all: features),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeClient implements NuxieClient {
  _FakeClient();

  final ValueNotifier<NuxieStatus> statusNotifier = ValueNotifier(
    NuxieStatus.unconfigured,
  );
  final StreamController<NuxieStatus> statusController =
      StreamController<NuxieStatus>.broadcast();
  final ValueNotifier<NuxieFeatureSnapshot> featureNotifier = ValueNotifier(
    NuxieFeatureSnapshot.unknown(),
  );

  @override
  ValueListenable<NuxieStatus> get status => statusNotifier;

  @override
  Stream<NuxieStatus> get statusStream => statusController.stream;

  @override
  ValueListenable<NuxieFeatureSnapshot> get features => featureNotifier;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _TestRevenueCatDelegate implements RevenueCatPurchaseDelegate {
  @override
  Future<RevenueCatPurchaseOutcome> purchaseProduct(
    NuxieStoreProduct product,
  ) async => const RevenueCatPurchaseOutcome.purchased();

  @override
  Future<RevenueCatRestoreOutcome> restorePurchases() async =>
      const RevenueCatRestoreOutcome.restored();
}

class _TestSuperwallDelegate implements SuperwallPurchaseDelegate {
  @override
  Future<SuperwallPurchaseOutcome> purchaseProduct(
    NuxieStoreProduct product,
  ) async => const SuperwallPurchaseOutcome.pending();

  @override
  Future<SuperwallRestoreOutcome> restorePurchases() async =>
      const SuperwallRestoreOutcome.noPurchases();
}

const _iosProduct = NuxieStoreProduct(
  productId: 'pro_yearly',
  storeProductId: 'com.acme.pro.yearly',
  platform: 'ios',
);

const _androidProduct = NuxieStoreProduct(
  productId: 'pro_yearly',
  storeProductId: 'pro_yearly_sub',
  platform: 'android',
  basePlanId: 'yearly',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RevenueCatPurchaseController', () {
    test('maps outcomes and active entitlements cleanly', () async {
      final controller = RevenueCatPurchaseController(
        purchaseProduct: (product) {
          switch (product.storeProductId) {
            case 'ok':
              return const RevenueCatPurchaseOutcome.purchased();
            case 'cancel':
              return const RevenueCatPurchaseOutcome.cancelled();
            case 'pending':
              return const RevenueCatPurchaseOutcome.pending();
            default:
              return const RevenueCatPurchaseOutcome.failed('declined');
          }
        },
        restore: () =>
            RevenueCatRestoreOutcome.fromActiveEntitlements(const ['pro']),
      );

      expect(
        (await controller.purchase(
          const NuxieStoreProduct(
            productId: 'p1',
            storeProductId: 'ok',
            platform: 'ios',
          ),
        )).type,
        PurchaseResultType.purchased,
      );
      expect(
        (await controller.purchase(
          const NuxieStoreProduct(
            productId: 'p2',
            storeProductId: 'cancel',
            platform: 'ios',
          ),
        )).type,
        PurchaseResultType.cancelled,
      );
      expect(
        (await controller.purchase(
          const NuxieStoreProduct(
            productId: 'p3',
            storeProductId: 'pending',
            platform: 'ios',
          ),
        )).type,
        PurchaseResultType.pending,
      );
      final failed = await controller.purchase(
        const NuxieStoreProduct(
          productId: 'p4',
          storeProductId: 'other',
          platform: 'ios',
        ),
      );
      expect(failed.type, PurchaseResultType.failed);
      expect(failed.message, 'declined');

      expect((await controller.restorePurchases()).type, RestoreResultType.restored);
      expect(
        RevenueCatRestoreOutcome.fromActiveEntitlements(const []),
        isA<RevenueCatNoPurchasesToRestore>(),
      );
    });

    test('classifies PlatformException cancellation/pending and rejects blank SKU', () async {
      var mode = 'cancel_code';
      final controller = RevenueCatPurchaseController(
        purchaseProduct: (_) {
          switch (mode) {
            case 'cancel_code':
              throw PlatformException(code: '1', message: 'User cancelled');
            case 'cancel_details':
              throw PlatformException(
                code: '99',
                details: const {'userCancelled': true},
              );
            case 'pending':
              throw PlatformException(code: '20', message: 'Ask to buy');
            default:
              throw StateError('network down');
          }
        },
        restore: () => throw PlatformException(code: 'net', message: 'offline'),
      );

      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.cancelled);
      mode = 'cancel_details';
      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.cancelled);
      mode = 'pending';
      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.pending);
      mode = 'err';
      final failure = await controller.purchase(_iosProduct);
      expect(failure.type, PurchaseResultType.failed);
      expect(failure.message, contains('network down'));

      final blankSku = await controller.purchase(
        const NuxieStoreProduct(
          productId: 'p',
          storeProductId: '   ',
          platform: 'ios',
        ),
      );
      expect(blankSku.type, PurchaseResultType.failed);

      final restoreErr = await controller.restorePurchases();
      expect(restoreErr.type, RestoreResultType.failed);
      expect(restoreErr.message, 'offline');
    });

    test('fromDelegate forwards purchase and restore', () async {
      final controller = RevenueCatPurchaseController.fromDelegate(
        _TestRevenueCatDelegate(),
      );
      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.purchased);
      expect((await controller.restorePurchases()).type, RestoreResultType.restored);
    });
  });

  group('SuperwallPurchaseController', () {
    test('routes iOS and Android platform handlers cleanly', () async {
      final called = <String>[];
      final controller = SuperwallPurchaseController(
        purchaseFromAppStore: (product) {
          called.add('appstore:${product.storeProductId}');
          return const SuperwallPurchaseOutcome.purchased();
        },
        purchaseFromGooglePlay: (product) {
          called.add('play:${product.storeProductId}:${product.basePlanId}');
          return const SuperwallPurchaseOutcome.cancelled();
        },
        restore: () => const SuperwallRestoreOutcome.restored(),
      );

      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.purchased);
      expect(
        (await controller.purchase(_androidProduct)).type,
        PurchaseResultType.cancelled,
      );
      expect((await controller.restorePurchases()).type, RestoreResultType.restored);
      expect(called, [
        'appstore:com.acme.pro.yearly',
        'play:pro_yearly_sub:yearly',
      ]);
    });

    test('requires at least one handler and handles missing platform handler / errors', () async {
      expect(
        () => SuperwallPurchaseController(
          restore: () => const SuperwallRestoreOutcome.noPurchases(),
        ),
        throwsArgumentError,
      );

      final iosOnly = SuperwallPurchaseController(
        purchaseFromAppStore: (_) =>
            throw PlatformException(code: 'user_cancelled'),
        restore: () => const SuperwallRestoreOutcome.failed('store unavailable'),
      );
      expect((await iosOnly.purchase(_iosProduct)).type, PurchaseResultType.cancelled);
      final missingAndroid = await iosOnly.purchase(_androidProduct);
      expect(missingAndroid.type, PurchaseResultType.failed);
      expect(missingAndroid.message, contains('android'));

      final restoreFail = await iosOnly.restorePurchases();
      expect(restoreFail.type, RestoreResultType.failed);
      expect(restoreFail.message, 'store unavailable');
    });

    test('fromDelegate forwards purchase and restore', () async {
      final controller = SuperwallPurchaseController.fromDelegate(
        _TestSuperwallDelegate(),
      );
      expect((await controller.purchase(_iosProduct)).type, PurchaseResultType.pending);
      expect(
        (await controller.restorePurchases()).type,
        RestoreResultType.noPurchases,
      );
    });
  });

  group('NuxieScope, NuxieStatusBuilder, and NuxieFeatureBuilder', () {
    testWidgets('provides client via NuxieScope and rebuilds status & feature widgets', (tester) async {
      final client = _FakeClient();
      addTearDown(() async {
        client.statusNotifier.dispose();
        client.featureNotifier.dispose();
        await client.statusController.close();
      });

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: NuxieScope(
            client: client,
            child: Column(
              children: [
                NuxieStatusBuilder(
                  builder: (context, status) => Text('status:${status.name}'),
                ),
                NuxieFeatureBuilder(
                  featureId: 'pro',
                  builder: (context, access, state) =>
                      Text('pro:${access?.allowed ?? false}:${state.name}'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('status:unconfigured'), findsOneWidget);
      expect(find.text('pro:false:unknown'), findsOneWidget);

      client.statusNotifier.value = NuxieStatus.configured;
      client.featureNotifier.value = NuxieFeatureSnapshot(
        state: FeatureState.ready,
        all: const {
          'pro': FeatureAccess(featureId: 'pro', allowed: true),
        },
      );
      await tester.pump();

      expect(find.text('status:configured'), findsOneWidget);
      expect(find.text('pro:true:ready'), findsOneWidget);
    });

    testWidgets('NuxieScope.of throws FlutterError when missing and maybeOf returns null', (tester) async {
      NuxieClient? maybe;
      Object? caught;

      await tester.pumpWidget(
        Builder(
          builder: (context) {
            maybe = NuxieScope.maybeOf(context);
            try {
              NuxieScope.of(context);
            } catch (error) {
              caught = error;
            }
            return const SizedBox.shrink();
          },
        ),
      );

      expect(maybe, isNull);
      expect(caught, isA<FlutterError>());
    });
  });

  group('Nuxie.diagnose() and lifecycle status transitions', () {
    late _FakeDxPlatform platform;
    final client = Nuxie.instance;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      platform = _FakeDxPlatform();
      NuxieFlutterPlatform.instance = platform;
      await client.shutdown();
    });

    tearDown(() async {
      await client.shutdown();
      debugDefaultTargetPlatformOverride = null;
    });

    test('reports unconfigured, error, configuring, and configured snapshots with hints', () async {
      final statuses = <NuxieStatus>[];
      final sub = client.statusStream.listen(statuses.add);
      addTearDown(sub.cancel);

      final before = await client.diagnose();
      expect(before.sdkVersion, '0.14.0');
      expect(before.status, NuxieStatus.unconfigured);
      expect(before.configured, isFalse);
      expect(before.distinctId, isNull);
      expect(before.featureCount, 0);
      expect(before.lastError, isNull);
      expect(before.hints, isNotEmpty);

      // Failed configure transitions to error and records lastError + hint.
      platform.failConfigure = true;
      await expectLater(
        client.configure(
          const NuxieConfiguration(
            apiKeys: NuxieApiKeys(ios: 'ios_key', android: 'android_key'),
            environment: NuxieEnvironment.development,
          ),
        ),
        throwsA(isA<NuxieException>()),
      );
      final failedDiag = await client.diagnose();
      expect(failedDiag.status, NuxieStatus.error);
      expect(failedDiag.configured, isFalse);
      expect(failedDiag.lastError, contains('invalidApiKey'));
      expect(failedDiag.hints.join(' '), contains('Configuration failed'));

      // Successful configure transitions to configured and populates distinctId + features.
      platform.failConfigure = false;
      final gate = Completer<void>();
      platform.configureGate = gate;
      final configuringFuture = client.configure(
        const NuxieConfiguration(
          apiKeys: NuxieApiKeys(ios: 'ios_key', android: 'android_key'),
          environment: NuxieEnvironment.development,
        ),
      );
      expect(client.status.value, NuxieStatus.configuring);
      gate.complete();
      await configuringFuture;

      platform.emitReadyFeatures(const {
        'pro': FeatureAccess(featureId: 'pro', allowed: true),
        'credits': FeatureAccess(
          featureId: 'credits',
          allowed: true,
          isMetered: true,
          balance: 10,
        ),
      });

      final readyDiag = await client.diagnose();
      expect(readyDiag.sdkVersion, '0.14.0');
      expect(readyDiag.nativeVersion, '0.14.0');
      expect(readyDiag.contractVersion, 5);
      expect(readyDiag.status, NuxieStatus.configured);
      expect(readyDiag.configured, isTrue);
      expect(readyDiag.featureState, FeatureState.ready);
      expect(readyDiag.distinctId, 'user_42');
      expect(readyDiag.featureCount, 2);
      expect(readyDiag.lastError, isNull);
      expect(
        readyDiag.hints.any((h) => h.contains('NuxieEnvironment.development')),
        isTrue,
      );
      expect(readyDiag.toJson()['distinctId'], 'user_42');
      expect(readyDiag.toJson()['featureCount'], 2);

      await Future<void>.delayed(Duration.zero);
      expect(
        statuses,
        containsAllInOrder([
          NuxieStatus.configuring,
          NuxieStatus.error,
          NuxieStatus.configuring,
          NuxieStatus.configured,
        ]),
      );
    });
  });

  group('NuxView intrinsic sizing', () {
    late _FakeDxPlatform platform;

    setUp(() async {
      platform = _FakeDxPlatform();
      NuxieFlutterPlatform.instance = platform;
      await Nux.resetForTesting();
    });

    tearDown(() async {
      await Nux.resetForTesting();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'delivers deduplicated native intrinsic sizes to NuxView callback and controller',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final controller = NuxViewController();
        final reported = <Size>[];

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: NuxView(
              source: const NuxSource.flutterAsset('assets/card.nux'),
              controller: controller,
              onIntrinsicSizeChanged: reported.add,
            ),
          ),
        );

        final uiKitView = tester.widget<UiKitView>(find.byType(UiKitView));
        final sessionId =
            (jsonDecode(uiKitView.creationParams as String)
                    as Map<String, dynamic>)['sessionId']
                as String;

        expect(controller.intrinsicSize.value, isNull);

        // Invalid dimensions are ignored.
        platform.intrinsicSizes.add(
          NuxIntrinsicSizeEvent(sessionId: sessionId, width: 0, height: 100),
        );
        platform.intrinsicSizes.add(
          NuxIntrinsicSizeEvent(
            sessionId: sessionId,
            width: double.nan,
            height: 100,
          ),
        );
        expect(reported, isEmpty);

        // Valid size is delivered once and deduplicated on repeat.
        platform.intrinsicSizes.add(
          NuxIntrinsicSizeEvent(sessionId: sessionId, width: 390, height: 420),
        );
        platform.intrinsicSizes.add(
          NuxIntrinsicSizeEvent(sessionId: sessionId, width: 390, height: 420),
        );
        expect(reported, [const Size(390, 420)]);
        expect(controller.intrinsicSize.value, const Size(390, 420));

        // Subsequent resize updates both callback and controller listenable.
        platform.intrinsicSizes.add(
          NuxIntrinsicSizeEvent(sessionId: sessionId, width: 390, height: 280),
        );
        expect(reported, [const Size(390, 420), const Size(390, 280)]);
        expect(controller.intrinsicSize.value, const Size(390, 280));

        // Unmounting clears controller intrinsicSize cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(controller.intrinsicSize.value, isNull);
        expect(platform.disposedViews, [sessionId]);
      },
    );
  });
}
