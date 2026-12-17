import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter/nuxie_flutter.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

class _FakeStandalonePlatform extends NuxieFlutterPlatform {
  final outcomeController = StreamController<NuxOutcomeEvent>.broadcast(sync: true);
  final externController = StreamController<NuxExternCallEvent>.broadcast(sync: true);
  final storeController = StreamController<NuxStoreRequestEvent>.broadcast(sync: true);

  final preloadedSources = <NuxSource>[];
  final presentedPayloads = <NuxSessionStartPayload>[];
  final updatedResources = <MapEntry<String, Map<String, NuxValue>>>[];
  final updatedColorSchemes = <MapEntry<String, NuxColorSchemeMode>>[];
  final updatedHandlers = <String>[];
  final dismissedSessions = <MapEntry<String, String?>>[];
  final disposedViews = <String>[];
  final completedExterns = <String, NuxCallResult>{};
  final completedProducts = <String, NuxStoreProductResult>{};
  final completedHas = <String, NuxStoreHasResult>{};
  final completedStatuses = <String, NuxStorePurchaseStatus>{};
  final backPressSessions = <String>[];
  bool backPressResult = false;
  PlatformException? nextUpdateResourcesError;
  PlatformException? nextUpdateHandlersError;
  Completer<void>? updateResourcesGate;
  Completer<void>? updateHandlersGate;

  @override
  Stream<NuxOutcomeEvent> get nuxOutcomes => outcomeController.stream;

  @override
  Stream<NuxExternCallEvent> get nuxExternCalls => externController.stream;

  @override
  Stream<NuxStoreRequestEvent> get nuxStoreRequests => storeController.stream;

  @override
  Future<void> nuxPreload(NuxSource source) async {
    preloadedSources.add(source);
  }

  @override
  Future<void> nuxPresent(NuxSessionStartPayload payload) async {
    presentedPayloads.add(payload);
  }

  @override
  Future<void> nuxUpdateResources(
    String sessionId,
    Map<String, NuxValue> resources,
  ) async {
    final gate = updateResourcesGate;
    if (gate != null) {
      updateResourcesGate = null;
      await gate.future;
    }
    final err = nextUpdateResourcesError;
    if (err != null) {
      nextUpdateResourcesError = null;
      throw err;
    }
    updatedResources.add(MapEntry(sessionId, resources));
  }

  @override
  Future<void> nuxSetColorScheme(
    String sessionId,
    NuxColorSchemeMode colorScheme,
  ) async {
    updatedColorSchemes.add(MapEntry(sessionId, colorScheme));
  }

  @override
  Future<void> nuxUpdateHandlers(
    String sessionId, {
    required List<NuxExternKey> sendKeys,
    required List<NuxExternKey> sourceKeys,
    required bool useDefaultAppAdapter,
    required String storeMode,
  }) async {
    final gate = updateHandlersGate;
    if (gate != null) {
      updateHandlersGate = null;
      await gate.future;
    }
    final err = nextUpdateHandlersError;
    if (err != null) {
      nextUpdateHandlersError = null;
      throw err;
    }
    updatedHandlers.add(
      '$sessionId:${sendKeys.length}:${sourceKeys.length}:$useDefaultAppAdapter:$storeMode',
    );
  }

  @override
  Future<bool> nuxHandleBackPress(String sessionId) async {
    backPressSessions.add(sessionId);
    return backPressResult;
  }

  @override
  Future<void> nuxDismiss(String sessionId, {String? reason}) async {
    dismissedSessions.add(MapEntry(sessionId, reason));
    outcomeController.add(
      NuxOutcomeEvent(
        sessionId: sessionId,
        outcome: NuxOutcome.dismissed(reason: reason),
      ),
    );
  }

  @override
  Future<void> nuxDisposeView(String sessionId) async {
    disposedViews.add(sessionId);
  }

  @override
  Future<void> completeNuxExternCall(
    String requestId,
    NuxCallResult result,
  ) async {
    completedExterns[requestId] = result;
  }

  @override
  Future<void> completeNuxStoreProduct(
    String requestId,
    NuxStoreProductResult result,
  ) async {
    completedProducts[requestId] = result;
  }

  @override
  Future<void> completeNuxStoreHas(
    String requestId,
    NuxStoreHasResult result,
  ) async {
    completedHas[requestId] = result;
  }

  @override
  Future<void> completeNuxStoreStatus(
    String requestId,
    NuxStorePurchaseStatus status,
  ) async {
    completedStatuses[requestId] = status;
  }

  // Cloud methods intentionally throw if ever invoked by standalone Nux.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected cloud platform call: ${invocation.memberName}');
}

class _TestStoreDelegate extends NuxStoreDelegate {
  @override
  FutureOr<NuxStoreProduct?> product(String id) {
    if (id == 'offline') {
      throw const NuxStoreError.offline('No internet');
    }
    if (id == 'pro') {
      return const NuxStoreProduct(
        id: 'pro',
        title: 'Pro',
        price: r'$9.99',
        period: 'month',
        owned: false,
      );
    }
    return null;
  }

  @override
  FutureOr<bool> has(String id) => id == 'owned_sku';

  @override
  FutureOr<NuxStorePurchaseStatus> purchase(String productId) =>
      productId == 'pro'
          ? NuxStorePurchaseStatus.completed
          : NuxStorePurchaseStatus.canceled;

  @override
  FutureOr<NuxStorePurchaseStatus> restore() => NuxStorePurchaseStatus.completed;
}

void main() {
  late _FakeStandalonePlatform fake;

  setUp(() async {
    fake = _FakeStandalonePlatform();
    NuxieFlutterPlatform.instance = fake;
    await Nux.resetForTesting();
  });

  tearDown(() async {
    await Nux.resetForTesting();
    debugDefaultTargetPlatformOverride = null;
  });

  test('preload and present run with zero Nuxie.configure calls', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(Nuxie.instance.isConfigured, isFalse);

    const source = NuxSource.flutterAsset('assets/onboarding.nux');
    await Nux.preload(source);
    expect(fake.preloadedSources, [source]);

    NuxOutcome? observedOutcome;
    final handle = await Nux.present(
      source,
      configuration: NuxConfiguration(
        resources: {'step': NuxValue.number(1)},
        colorScheme: NuxColorSchemeMode.dark,
        onOutcome: (outcome) => observedOutcome = outcome,
      ),
    );
    expect(Nuxie.instance.isConfigured, isFalse);
    expect(fake.presentedPayloads.length, 1);
    expect(fake.presentedPayloads.single.sessionId, handle.sessionId);

    await handle.setResource('step', NuxValue.number(2));
    expect(fake.updatedResources.last.key, handle.sessionId);
    expect(fake.updatedResources.last.value['step'], NuxValue.number(2));

    await handle.setColorScheme(NuxColorSchemeMode.light);
    expect(fake.updatedColorSchemes.last.value, NuxColorSchemeMode.light);

    await handle.dismiss(reason: 'user_closed');
    final outcome = await handle.onOutcome;
    expect(outcome, const NuxOutcome.dismissed(reason: 'user_closed'));
    expect(observedOutcome, outcome);
    expect(handle.outcome, outcome);
  });

  test('routes async library-qualified extern handlers and custom store delegate', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final receivedCalls = <NuxExternCall>[];
    final handle = await Nux.present(
      const NuxSource.appBundle('paywall.nux'),
      configuration: NuxConfiguration(
        store: NuxStoreConfig.custom(_TestStoreDelegate()),
        sendHandlers: {
          const NuxExternKey(library: 'acme/events', name: 'log'): (call) {
            receivedCalls.add(call);
            return const NuxCallResult.ok();
          },
        },
        sourceHandlers: {
          const NuxExternKey(library: 'acme/account', name: 'tier'): (call) async {
            receivedCalls.add(call);
            return const NuxCallResult.ok(NuxValue.string('enterprise'));
          },
          const NuxExternKey(name: 'boom'): (_) => throw StateError('kaboom'),
        },
      ),
    );

    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'ext-1',
        sessionId: handle.sessionId,
        kind: 'send',
        call: NuxExternCall(
          library: 'acme/events',
          name: 'log',
          awaited: false,
          arguments: {'name': const NuxValue.string('shown')},
        ),
      ),
    );
    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'ext-2',
        sessionId: handle.sessionId,
        kind: 'source',
        call: NuxExternCall(
          library: 'acme/account',
          name: 'tier',
          awaited: true,
        ),
      ),
    );
    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'ext-3',
        sessionId: handle.sessionId,
        kind: 'source',
        call: NuxExternCall(name: 'boom', awaited: true),
      ),
    );
    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'ext-4',
        sessionId: handle.sessionId,
        kind: 'source',
        call: NuxExternCall(library: 'other/lib', name: 'missing', awaited: true),
      ),
    );

    fake.storeController.add(
      NuxStoreRequestEvent(
        requestId: 'st-1',
        sessionId: handle.sessionId,
        operation: 'product',
        productId: 'pro',
      ),
    );
    fake.storeController.add(
      NuxStoreRequestEvent(
        requestId: 'st-2',
        sessionId: handle.sessionId,
        operation: 'product',
        productId: 'offline',
      ),
    );
    fake.storeController.add(
      NuxStoreRequestEvent(
        requestId: 'st-3',
        sessionId: handle.sessionId,
        operation: 'has',
        productId: 'owned_sku',
      ),
    );
    fake.storeController.add(
      NuxStoreRequestEvent(
        requestId: 'st-4',
        sessionId: handle.sessionId,
        operation: 'purchase',
        productId: 'pro',
      ),
    );
    fake.storeController.add(
      NuxStoreRequestEvent(
        requestId: 'st-5',
        sessionId: handle.sessionId,
        operation: 'restore',
      ),
    );

    await Future<void>.delayed(Duration.zero);

    expect(receivedCalls.length, 2);
    expect(fake.completedExterns['ext-1'], isA<NuxCallOk>());
    final tierReply = fake.completedExterns['ext-2'] as NuxCallOk;
    expect(tierReply.value, const NuxValue.string('enterprise'));
    final boomReply = fake.completedExterns['ext-3'] as NuxCallFailure;
    expect(boomReply.code, NuxFailureCode.error);
    expect(boomReply.reason, 'handler_exception');
    final missingReply = fake.completedExterns['ext-4'] as NuxCallFailure;
    expect(missingReply.code, NuxFailureCode.refused);
    expect(missingReply.reason, 'unhandled_extern');

    expect(fake.completedProducts['st-1']?.product?.id, 'pro');
    expect(fake.completedProducts['st-2']?.errorCode, NuxStoreErrorCode.offline);
    expect(fake.completedHas['st-3']?.owned, isTrue);
    expect(fake.completedStatuses['st-4'], NuxStorePurchaseStatus.completed);
    expect(fake.completedStatuses['st-5'], NuxStorePurchaseStatus.completed);

    fake.outcomeController.add(
      NuxOutcomeEvent(
        sessionId: handle.sessionId,
        outcome: const NuxOutcome.exited(),
      ),
    );
    expect(await handle.onOutcome, const NuxOutcome.exited());
  });

  test('failed modal updateHandlers preserves existing Dart registrations', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var originalCalls = 0;
    var replacementCalls = 0;
    final handle = await Nux.present(
      const NuxSource.appBundle('paywall.nux'),
      configuration: NuxConfiguration(
        sendHandlers: {
          const NuxExternKey(name: 'track'): (_) {
            originalCalls += 1;
            return const NuxCallResult.ok(NuxValue.string('orig'));
          },
        },
      ),
    );

    fake.nextUpdateHandlersError = PlatformException(
      code: 'unsupportedOperation',
      message: 'iOS modal cannot change keys',
    );
    await expectLater(
      handle.updateHandlers(
        sendHandlers: {
          const NuxExternKey(name: 'other'): (_) {
            replacementCalls += 1;
            return const NuxCallResult.ok(NuxValue.string('new'));
          },
        },
      ),
      throwsA(
        isA<NuxieException>().having((e) => e.code, 'code', 'unsupportedOperation'),
      ),
    );

    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'ext-keep',
        sessionId: handle.sessionId,
        kind: 'send',
        call: NuxExternCall(name: 'track', awaited: false),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(originalCalls, 1);
    expect(replacementCalls, 0);
    final reply = fake.completedExterns['ext-keep'] as NuxCallOk;
    expect(reply.value, const NuxValue.string('orig'));
  });

  testWidgets(
    'NuxView buffers updates until onPlatformViewCreated, flushes them, and disposes cleanly',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
    final controller = NuxViewController();
    NuxOutcome? outcome;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: NuxView(
          source: const NuxSource.flutterAsset('assets/card.nux'),
          resources: {'plan': const NuxValue.string('free')},
          colorScheme: NuxColorSchemeMode.system,
          controller: controller,
          onOutcome: (value) => outcome = value,
        ),
      ),
    );

    expect(Nuxie.instance.isConfigured, isFalse);
    expect(controller.isAttached, isTrue);
    final uiKitView = tester.widget<UiKitView>(find.byType(UiKitView));
    expect(uiKitView.viewType, nuxPlatformViewType);
    expect(uiKitView.onPlatformViewCreated, isNotNull);
    final params =
        jsonDecode(uiKitView.creationParams as String) as Map<String, dynamic>;
    final sessionId = params['sessionId'] as String;
    expect(params['source']['kind'], 'flutter_asset');
    expect(params['source']['assetKey'], 'assets/card.nux');

    // Updates before onPlatformViewCreated must be buffered rather than dropped.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: NuxView(
          source: const NuxSource.flutterAsset('assets/card.nux'),
          resources: {'plan': const NuxValue.string('pro')},
          colorScheme: NuxColorSchemeMode.dark,
          controller: controller,
          onOutcome: (value) => outcome = value,
        ),
      ),
    );
    await controller.setResource('seats', NuxValue.number(5));
    expect(fake.updatedResources, isEmpty);
    expect(fake.updatedColorSchemes, isEmpty);

    // Simulate platform view creation callback and verify buffered updates flush.
    uiKitView.onPlatformViewCreated!(42);
    await tester.pump();

    expect(fake.updatedResources.single.key, sessionId);
    expect(
      fake.updatedResources.single.value['plan'],
      const NuxValue.string('pro'),
    );
    expect(
      fake.updatedResources.single.value['seats'],
      NuxValue.number(5),
    );
    expect(fake.updatedColorSchemes.single.value, NuxColorSchemeMode.dark);

    // Post-creation updates dispatch immediately.
    await controller.setResource('seats', NuxValue.number(10));
    expect(fake.updatedResources.length, 2);
    expect(fake.updatedResources.last.value['seats'], NuxValue.number(10));

    await controller.dismiss(reason: 'host_dismiss');
    expect(outcome, const NuxOutcome.dismissed(reason: 'host_dismiss'));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(controller.isAttached, isFalse);
    expect(fake.disposedViews, [sessionId]);
  });

  testWidgets(
    'NuxView renders AndroidView on Android and remounts on source change',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: NuxView(source: NuxSource.appBundle('first.nux')),
      ),
    );
    final firstView = tester.widget<AndroidView>(find.byType(AndroidView));
    final firstSessionId =
        (jsonDecode(firstView.creationParams as String) as Map<String, dynamic>)['sessionId'] as String;

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: NuxView(source: NuxSource.appBundle('second.nux')),
      ),
    );
    final secondView = tester.widget<AndroidView>(find.byType(AndroidView));
    final secondSessionId =
        (jsonDecode(secondView.creationParams as String) as Map<String, dynamic>)['sessionId'] as String;

    expect(secondSessionId, isNot(firstSessionId));
    expect(fake.disposedViews, [firstSessionId]);
  });

  test('preserves fire-and-forget send arriving after terminal outcome', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final seen = <String>[];
    final handle = await Nux.present(
      const NuxSource.appBundle('finish.nux'),
      configuration: NuxConfiguration(
        sendHandlers: {
          const NuxExternKey(library: 'acme/analytics', name: 'completed'): (call) {
            seen.add(call.name);
            return const NuxCallResult.ok();
          },
        },
      ),
    );

    fake.outcomeController.add(
      NuxOutcomeEvent(
        sessionId: handle.sessionId,
        outcome: const NuxOutcome.exited(),
      ),
    );
    expect(await handle.onOutcome, const NuxOutcome.exited());

    // Fire-and-forget send issued just before exit still routes to the handler.
    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'late-send',
        sessionId: handle.sessionId,
        kind: 'send',
        call: NuxExternCall(
          library: 'acme/analytics',
          name: 'completed',
          awaited: false,
        ),
      ),
    );
    // Awaited source call after exit still refuses cleanly.
    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'late-source',
        sessionId: handle.sessionId,
        kind: 'source',
        call: NuxExternCall(
          library: 'acme/analytics',
          name: 'completed',
          awaited: true,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(seen, ['completed']);
    expect(fake.completedExterns['late-send'], isA<NuxCallOk>());
    final sourceReply = fake.completedExterns['late-source'] as NuxCallFailure;
    expect(sourceReply.reason, 'session_closed');
  });

  test('returns shape failure when extern handler returns unencodable value', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    NuxValue tooDeep = const NuxValue.nullValue();
    for (var i = 0; i < NuxValue.maxNestingDepth + 1; i++) {
      tooDeep = NuxValue.list([tooDeep]);
    }
    final handle = await Nux.present(
      const NuxSource.appBundle('shape.nux'),
      configuration: NuxConfiguration(
        sourceHandlers: {
          const NuxExternKey(name: 'deep'): (_) => NuxCallResult.ok(tooDeep),
        },
      ),
    );

    fake.externController.add(
      NuxExternCallEvent(
        requestId: 'bad-shape',
        sessionId: handle.sessionId,
        kind: 'source',
        call: NuxExternCall(name: 'deep', awaited: true),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final reply = fake.completedExterns['bad-shape'] as NuxCallFailure;
    expect(reply.code, NuxFailureCode.shape);
    expect(reply.reason, 'invalid_extern_value');
  });

  test('overlapping modal updateHandlers serialize without losing fields', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final handle = await Nux.present(const NuxSource.appBundle('modal.nux'));
    final gate = Completer<void>();
    fake.updateHandlersGate = gate;

    final first = handle.updateHandlers(
      sendHandlers: {
        const NuxExternKey(name: 'a'): (_) => const NuxCallResult.ok(),
      },
    );
    final second = handle.updateHandlers(
      sourceHandlers: {
        const NuxExternKey(name: 'b'): (_) => const NuxCallResult.ok(),
      },
    );

    gate.complete();
    await Future.wait([first, second]);

    expect(fake.updatedHandlers.length, 2);
    expect(fake.updatedHandlers[0], '${handle.sessionId}:1:0:true:default');
    expect(fake.updatedHandlers[1], '${handle.sessionId}:1:1:true:default');
  });

  testWidgets(
    'NuxView serializes live updates, recovers from flush failure, handles teardown cancellation, rejects pre-mount dismiss, and intercepts Android Back',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final controller = NuxViewController();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => NuxView(
                      source: const NuxSource.appBundle('flow.nux'),
                      controller: controller,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final androidView = tester.widget<AndroidView>(find.byType(AndroidView));
      final sessionId =
          (jsonDecode(androidView.creationParams as String)
                  as Map<String, dynamic>)['sessionId']
              as String;

      // Buffer resource + dark mode, stall resource flush, then request light mode mid-flush.
      await controller.setResource('step', NuxValue.number(1));
      await controller.setColorScheme(NuxColorSchemeMode.dark);
      final flushGate = Completer<void>();
      fake.updateResourcesGate = flushGate;

      androidView.onPlatformViewCreated!(7);
      await controller.setColorScheme(NuxColorSchemeMode.light);
      flushGate.complete();
      await tester.pump();
      await tester.pump();

      expect(fake.updatedColorSchemes.last.value, NuxColorSchemeMode.light);

      // Android Back via handlePopRoute intercepts before Navigator pops when Experience consumes Back.
      fake.backPressResult = true;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NuxView), findsOneWidget);
      expect(fake.backPressSessions, [sessionId]);

      // When Experience declines Back, PopScope allows the pushed route to pop cleanly.
      fake.backPressResult = false;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NuxView), findsNothing);
      expect(find.text('open'), findsOneWidget);

      // Buffered resource failure still transitions binding to usable live state.
      final savedOnError = FlutterError.onError;
      final reportedErrors = <FlutterErrorDetails>[];
      FlutterError.onError = reportedErrors.add;
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: NuxView(
              source: const NuxSource.appBundle('recover.nux'),
              controller: controller,
            ),
          ),
        );
        final recoverView = tester.widget<AndroidView>(find.byType(AndroidView));
        await controller.setResource('bad', NuxValue.number(1));
        fake.nextUpdateResourcesError = PlatformException(
          code: 'invalidValue',
          message: 'rejected',
        );
        recoverView.onPlatformViewCreated!(8);
        await tester.pump();
        expect(reportedErrors.length, 1);

        // Subsequent live update still dispatches cleanly after flush recovery.
        await controller.setColorScheme(NuxColorSchemeMode.dark);
        expect(fake.updatedColorSchemes.last.value, NuxColorSchemeMode.dark);

        // Unmounting while a live widget-owned update is queued must not throw uncaught viewDisposed.
        final liveGate = Completer<void>();
        fake.updateResourcesGate = liveGate;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: NuxView(
              source: const NuxSource.appBundle('recover.nux'),
              resources: {'a': NuxValue.number(2)},
              colorScheme: NuxColorSchemeMode.light,
              controller: controller,
            ),
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        liveGate.complete();
        await tester.pump();
      } finally {
        FlutterError.onError = savedOnError;
      }

      // Queue dismiss before platform view creation, then unmount -> rejects with dismissCancelled.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: NuxView(
            source: const NuxSource.appBundle('flow_v2.nux'),
            controller: controller,
          ),
        ),
      );
      final pendingDismiss = controller.dismiss(reason: 'canceled_before_mount');
      final dismissExpectation = expectLater(
        pendingDismiss,
        throwsA(
          isA<NuxieException>().having((e) => e.code, 'code', 'dismissCancelled'),
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await dismissExpectation;
    },
  );
}
