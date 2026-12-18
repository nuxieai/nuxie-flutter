import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nuxie_flutter_native/nuxie_flutter_native.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

/// Platform view identifier shared by Flutter's `UiKitView` / `AndroidView`
/// and the native iOS / Android standalone view factories.
const String nuxPlatformViewType = 'io.nuxie.flutter/nux_view';

/// Live handle controlling a modally presented standalone Nux Experience
/// opened via [Nux.present].
final class NuxPresentationHandle {
  NuxPresentationHandle._({
    required this.sessionId,
    required Future<NuxOutcome> outcomeFuture,
    required NuxOutcome? Function() currentOutcome,
    required Future<void> Function(Map<String, NuxValue>) updateResources,
    required Future<void> Function(NuxColorSchemeMode) setColorScheme,
    required Future<void> Function({
      Map<NuxExternKey, NuxExternHandler>? sendHandlers,
      Map<NuxExternKey, NuxExternHandler>? sourceHandlers,
      bool? useDefaultAppAdapter,
      NuxStoreConfig? store,
    })
    updateHandlers,
    required Future<void> Function({String? reason}) dismiss,
  }) : _outcomeFuture = outcomeFuture,
       _currentOutcome = currentOutcome,
       _updateResources = updateResources,
       _setColorScheme = setColorScheme,
       _updateHandlers = updateHandlers,
       _dismiss = dismiss;

  final String sessionId;
  final Future<NuxOutcome> _outcomeFuture;
  final NuxOutcome? Function() _currentOutcome;
  final Future<void> Function(Map<String, NuxValue>) _updateResources;
  final Future<void> Function(NuxColorSchemeMode) _setColorScheme;
  final Future<void> Function({
    Map<NuxExternKey, NuxExternHandler>? sendHandlers,
    Map<NuxExternKey, NuxExternHandler>? sourceHandlers,
    bool? useDefaultAppAdapter,
    NuxStoreConfig? store,
  })
  _updateHandlers;
  final Future<void> Function({String? reason}) _dismiss;

  /// Terminal outcome emitted by this presentation, or `null` while active.
  NuxOutcome? get outcome => _currentOutcome();

  /// Completes once the Experience exits, is dismissed, or fails.
  Future<NuxOutcome> get onOutcome => _outcomeFuture;

  /// Reactively updates host-supplied `resource client` values while presented.
  Future<void> updateResources(Map<String, NuxValue> resources) =>
      _updateResources(resources);

  /// Convenience helper updating a single host-supplied `resource client` value.
  Future<void> setResource(String name, NuxValue value) =>
      _updateResources({name: value});

  /// Updates the color scheme override on the active presentation.
  Future<void> setColorScheme(NuxColorSchemeMode colorScheme) =>
      _setColorScheme(colorScheme);

  /// Replaces custom extern handlers or adapters in place while presented.
  Future<void> updateHandlers({
    Map<NuxExternKey, NuxExternHandler>? sendHandlers,
    Map<NuxExternKey, NuxExternHandler>? sourceHandlers,
    bool? useDefaultAppAdapter,
    NuxStoreConfig? store,
  }) => _updateHandlers(
    sendHandlers: sendHandlers,
    sourceHandlers: sourceHandlers,
    useDefaultAppAdapter: useDefaultAppAdapter,
    store: store,
  );

  /// Programmatically dismisses the presented Experience, retiring any
  /// persisted checkpoint and emitting [NuxOutcome.dismissed].
  Future<void> dismiss({String? reason}) => _dismiss(reason: reason);
}

/// Zero-cloud standalone entrypoint for loading, verifying, and presenting
/// compiled `.nux` Experience bundles directly inside a Flutter app without
/// calling `Nuxie.instance.configure`, without a Nuxie API key, and without
/// any Nuxie Cloud connection.
final class Nux {
  Nux._();

  static final _NuxStandaloneCoordinator _coordinator =
      _NuxStandaloneCoordinator();

  /// Loads, cryptographically verifies (according to [source.trust]), and
  /// warms a standalone `.nux` bundle in the native cache without presenting UI.
  static Future<void> preload(NuxSource source) async {
    _assertSupportedPlatform();
    // Validate client-side wire invariants before crossing the platform channel.
    source.toWireJson();
    final platform = _coordinator.ensureBound();
    await _translate(() => platform.nuxPreload(source));
  }

  /// Loads, verifies, and modally presents a standalone `.nux` Experience over
  /// the active iOS `UIViewController` or Android `Activity` with zero Nuxie
  /// Cloud dependency.
  static Future<NuxPresentationHandle> present(
    NuxSource source, {
    NuxConfiguration? configuration,
  }) async {
    _assertSupportedPlatform();
    final config = configuration ?? NuxConfiguration();
    final sessionId = _coordinator.newSessionId();
    final payload = NuxSessionStartPayload(
      sessionId: sessionId,
      source: source,
      configuration: config,
    );
    // Validate source & NuxValue payloads before registering or crossing JNI/ObjC.
    payload.toWireJsonString();
    final platform = _coordinator.ensureBound();
    final registration = _coordinator.register(
      sessionId: sessionId,
      configuration: config,
    );
    try {
      await _translate(() => platform.nuxPresent(payload));
    } catch (_) {
      _coordinator.unregister(sessionId);
      rethrow;
    }

    return NuxPresentationHandle._(
      sessionId: sessionId,
      outcomeFuture: registration.completer.future,
      currentOutcome: () => registration.outcome,
      updateResources: (resources) async {
        if (resources.isEmpty || registration.outcome != null) return;
        await _translate(
          () => platform.nuxUpdateResources(sessionId, resources),
        );
      },
      setColorScheme: (colorScheme) async {
        if (registration.outcome != null) return;
        await _translate(
          () => platform.nuxSetColorScheme(sessionId, colorScheme),
        );
      },
      updateHandlers: ({
        Map<NuxExternKey, NuxExternHandler>? sendHandlers,
        Map<NuxExternKey, NuxExternHandler>? sourceHandlers,
        bool? useDefaultAppAdapter,
        NuxStoreConfig? store,
      }) async {
        final previous = registration.handlerUpdateChain;
        final gate = Completer<void>();
        registration.handlerUpdateChain = gate.future.catchError((Object _) {});
        await previous;
        try {
          if (registration.outcome != null) {
            gate.complete();
            return;
          }
          final nextSendHandlers = sendHandlers != null
              ? Map<NuxExternKey, NuxExternHandler>.unmodifiable(sendHandlers)
              : registration.sendHandlers;
          final nextSourceHandlers = sourceHandlers != null
              ? Map<NuxExternKey, NuxExternHandler>.unmodifiable(sourceHandlers)
              : registration.sourceHandlers;
          final nextUseDefaultAppAdapter =
              useDefaultAppAdapter ?? registration.useDefaultAppAdapter;
          final nextStore = store ?? registration.store;
          await _translate(
            () => platform.nuxUpdateHandlers(
              sessionId,
              sendKeys: nextSendHandlers.keys.toList(growable: false),
              sourceKeys: nextSourceHandlers.keys.toList(growable: false),
              useDefaultAppAdapter: nextUseDefaultAppAdapter,
              storeMode: nextStore.wireMode,
            ),
          );
          if (registration.outcome == null) {
            registration.sendHandlers = nextSendHandlers;
            registration.sourceHandlers = nextSourceHandlers;
            registration.useDefaultAppAdapter = nextUseDefaultAppAdapter;
            registration.store = nextStore;
          }
          gate.complete();
        } catch (error, stackTrace) {
          gate.completeError(error, stackTrace);
          rethrow;
        }
      },
      dismiss: ({String? reason}) async {
        if (registration.outcome != null) return;
        await _translate(() => platform.nuxDismiss(sessionId, reason: reason));
      },
    );
  }

  @visibleForTesting
  static Future<void> resetForTesting() => _coordinator.reset();

  static void _assertSupportedPlatform() {
    if (kIsWeb ||
        ![
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(defaultTargetPlatform)) {
      throw const NuxieException(
        code: 'unsupportedPlatform',
        message: 'Standalone Nux supports Flutter on iOS and Android.',
      );
    }
  }

  static Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      throw NuxieException(
        code: error.code,
        message: error.message ?? 'Native standalone Nux call failed.',
        details: error.details?.toString(),
      );
    } on MissingPluginException {
      throw const NuxieException(
        code: 'nativeUnavailable',
        message: 'Rebuild the iOS or Android app with the native plugin.',
      );
    }
  }
}

final class _NuxSessionRegistration {
  _NuxSessionRegistration({
    required this.sendHandlers,
    required this.sourceHandlers,
    required this.useDefaultAppAdapter,
    required this.store,
    required this.onOutcome,
    this.onIntrinsicSizeChanged,
  });

  Map<NuxExternKey, NuxExternHandler> sendHandlers;
  Map<NuxExternKey, NuxExternHandler> sourceHandlers;
  bool useDefaultAppAdapter;
  NuxStoreConfig store;
  void Function(NuxOutcome outcome)? onOutcome;
  void Function(Size size)? onIntrinsicSizeChanged;
  Size? lastIntrinsicSize;
  final Completer<NuxOutcome> completer = Completer<NuxOutcome>();
  NuxOutcome? outcome;
  Future<void> handlerUpdateChain = Future<void>.value();
}

final class _DrainingSession {
  _DrainingSession(this.registration, this.endedAt);

  final _NuxSessionRegistration registration;
  final DateTime endedAt;
}

final class _NuxStandaloneCoordinator {
  static const int _maxDrainingSessions = 32;
  static const Duration _drainingTtl = Duration(seconds: 10);

  final Random _random = Random.secure();
  final Map<String, _NuxSessionRegistration> _sessions = {};
  final Map<String, _DrainingSession> _drainingSessions = {};
  NuxieFlutterPlatform? _boundPlatform;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  String newSessionId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  NuxieFlutterPlatform ensureBound() {
    if (!NuxieFlutterPlatform.isRegistered) {
      registerNuxieFlutterNative();
    }
    final platform = NuxieFlutterPlatform.instance;
    if (!identical(_boundPlatform, platform)) {
      _rebind(platform);
    }
    return platform;
  }

  void _rebind(NuxieFlutterPlatform platform) {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _boundPlatform = platform;
    _subscriptions.addAll([
      platform.nuxOutcomes.listen(_handleOutcome),
      platform.nuxExternCalls.listen((event) {
        unawaited(_handleExternCall(platform, event));
      }),
      platform.nuxStoreRequests.listen((event) {
        unawaited(_handleStoreRequest(platform, event));
      }),
      platform.nuxIntrinsicSizes.listen(_handleIntrinsicSize),
    ]);
  }

  _NuxSessionRegistration register({
    required String sessionId,
    required NuxConfiguration configuration,
    void Function(Size size)? onIntrinsicSizeChanged,
  }) {
    final registration = _NuxSessionRegistration(
      sendHandlers: Map.unmodifiable(configuration.sendHandlers),
      sourceHandlers: Map.unmodifiable(configuration.sourceHandlers),
      useDefaultAppAdapter: configuration.useDefaultAppAdapter,
      store: configuration.store,
      onOutcome: configuration.onOutcome,
      onIntrinsicSizeChanged: onIntrinsicSizeChanged,
    );
    _sessions[sessionId] = registration;
    return registration;
  }

  void updateCallbacks(
    String sessionId, {
    required Map<NuxExternKey, NuxExternHandler> sendHandlers,
    required Map<NuxExternKey, NuxExternHandler> sourceHandlers,
    required bool useDefaultAppAdapter,
    required NuxStoreConfig store,
    required void Function(NuxOutcome outcome)? onOutcome,
    void Function(Size size)? onIntrinsicSizeChanged,
  }) {
    final registration = _sessions[sessionId];
    if (registration == null) return;
    registration.sendHandlers = Map.unmodifiable(sendHandlers);
    registration.sourceHandlers = Map.unmodifiable(sourceHandlers);
    registration.useDefaultAppAdapter = useDefaultAppAdapter;
    registration.store = store;
    registration.onOutcome = onOutcome;
    registration.onIntrinsicSizeChanged = onIntrinsicSizeChanged;
  }

  void unregister(String sessionId) {
    _sessions.remove(sessionId);
  }

  void _handleIntrinsicSize(NuxIntrinsicSizeEvent event) {
    if (!event.width.isFinite ||
        !event.height.isFinite ||
        event.width <= 0 ||
        event.height <= 0) {
      return;
    }
    final registration = _sessions[event.sessionId];
    if (registration == null || registration.outcome != null) return;
    final size = Size(event.width, event.height);
    if (registration.lastIntrinsicSize == size) return;
    registration.lastIntrinsicSize = size;
    registration.onIntrinsicSizeChanged?.call(size);
  }

  void _handleOutcome(NuxOutcomeEvent event) {
    final registration = _sessions.remove(event.sessionId);
    if (registration == null || registration.outcome != null) return;
    _retainForDrainingSends(event.sessionId, registration);
    registration.outcome = event.outcome;
    if (!registration.completer.isCompleted) {
      registration.completer.complete(event.outcome);
    }
    registration.onOutcome?.call(event.outcome);
  }

  void _retainForDrainingSends(
    String sessionId,
    _NuxSessionRegistration registration,
  ) {
    final now = DateTime.now();
    _pruneExpiredDrainingSessions(now);
    _drainingSessions.remove(sessionId);
    _drainingSessions[sessionId] = _DrainingSession(registration, now);
    while (_drainingSessions.length > _maxDrainingSessions) {
      _drainingSessions.remove(_drainingSessions.keys.first);
    }
  }

  _NuxSessionRegistration? _lookupDrainingSession(String sessionId) {
    final entry = _drainingSessions[sessionId];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.endedAt) > _drainingTtl) {
      _drainingSessions.remove(sessionId);
      return null;
    }
    return entry.registration;
  }

  void _pruneExpiredDrainingSessions(DateTime now) {
    _drainingSessions.removeWhere(
      (_, entry) => now.difference(entry.endedAt) > _drainingTtl,
    );
  }

  Future<void> _handleExternCall(
    NuxieFlutterPlatform platform,
    NuxExternCallEvent event,
  ) async {
    final bool isFireAndForgetSend = !event.call.awaited && event.kind == 'send';
    final registration = _sessions[event.sessionId] ??
        (isFireAndForgetSend ? _lookupDrainingSession(event.sessionId) : null);
    NuxCallResult result;
    if (registration == null) {
      result = NuxCallResult.failure(
        code: NuxFailureCode.refused,
        reason: 'session_closed',
        message: 'Standalone Nux session ${event.sessionId} is no longer active.',
      );
    } else {
      final key = event.call.key;
      final NuxExternHandler? handler =
          (event.call.awaited || event.kind == 'source')
          ? (registration.sourceHandlers[key] ?? registration.sendHandlers[key])
          : (registration.sendHandlers[key] ?? registration.sourceHandlers[key]);
      if (handler == null) {
        result = NuxCallResult.failure(
          code: NuxFailureCode.refused,
          reason: 'unhandled_extern',
          message: 'No Flutter handler registered for ${key.displayName}.',
        );
      } else {
        try {
          result = await handler(event.call);
        } catch (error) {
          result = NuxCallResult.failure(
            code: NuxFailureCode.error,
            reason: 'handler_exception',
            message: error.toString(),
          );
        }
      }
    }
    final validatedResult = _validateExternResult(result);
    try {
      await platform.completeNuxExternCall(event.requestId, validatedResult);
    } catch (_) {
      // Native watchdog settles any orphaned callback if the channel detached.
    }
  }

  static NuxCallResult _validateExternResult(NuxCallResult result) {
    try {
      switch (result) {
        case NuxCallOk(:final value):
          value?.toTaggedJson();
        case NuxCallFields(:final values):
          for (final item in values) {
            item.toTaggedJson();
          }
        case NuxCallFailure():
          break;
      }
      return result;
    } catch (error) {
      return NuxCallResult.failure(
        code: NuxFailureCode.shape,
        reason: 'invalid_extern_value',
        message: error.toString(),
      );
    }
  }

  Future<void> _handleStoreRequest(
    NuxieFlutterPlatform platform,
    NuxStoreRequestEvent event,
  ) async {
    final registration = _sessions[event.sessionId];
    final store = registration?.store;
    final delegate = store is NuxCustomStore ? store.delegate : null;

    switch (event.operation) {
      case 'product':
        NuxStoreProductResult response;
        if (delegate == null) {
          response = const NuxStoreProductResult.error(
            NuxStoreErrorCode.other,
            'No custom NuxStoreDelegate is registered for this session.',
          );
        } else {
          try {
            final product = await delegate.product(event.productId ?? '');
            response = NuxStoreProductResult.ok(product);
          } on NuxStoreError catch (error) {
            response = NuxStoreProductResult.error(error.code, error.message);
          } catch (error) {
            response = NuxStoreProductResult.error(
              NuxStoreErrorCode.other,
              error.toString(),
            );
          }
        }
        try {
          await platform.completeNuxStoreProduct(event.requestId, response);
        } catch (_) {}
      case 'has':
        NuxStoreHasResult response;
        if (delegate == null) {
          response = const NuxStoreHasResult.error(
            NuxStoreErrorCode.other,
            'No custom NuxStoreDelegate is registered for this session.',
          );
        } else {
          try {
            final owned = await delegate.has(event.productId ?? '');
            response = NuxStoreHasResult.ok(owned);
          } on NuxStoreError catch (error) {
            response = NuxStoreHasResult.error(error.code, error.message);
          } catch (error) {
            response = NuxStoreHasResult.error(
              NuxStoreErrorCode.other,
              error.toString(),
            );
          }
        }
        try {
          await platform.completeNuxStoreHas(event.requestId, response);
        } catch (_) {}
      case 'purchase':
        NuxStorePurchaseStatus status;
        if (delegate == null) {
          status = NuxStorePurchaseStatus.failed;
        } else {
          try {
            status = await delegate.purchase(event.productId ?? '');
          } catch (_) {
            status = NuxStorePurchaseStatus.failed;
          }
        }
        try {
          await platform.completeNuxStoreStatus(event.requestId, status);
        } catch (_) {}
      case 'restore':
        NuxStorePurchaseStatus status;
        if (delegate == null) {
          status = NuxStorePurchaseStatus.failed;
        } else {
          try {
            status = await delegate.restore();
          } catch (_) {
            status = NuxStorePurchaseStatus.failed;
          }
        }
        try {
          await platform.completeNuxStoreStatus(event.requestId, status);
        } catch (_) {}
    }
  }

  Future<void> reset() async {
    _sessions.clear();
    _drainingSessions.clear();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _boundPlatform = null;
  }
}

/// Package-private coordinator helpers used by [NuxView] and [NuxViewController].
String registerInlineNuxSession({
  required NuxConfiguration configuration,
  void Function(Size size)? onIntrinsicSizeChanged,
}) {
  final sessionId = Nux._coordinator.newSessionId();
  Nux._coordinator.ensureBound();
  Nux._coordinator.register(
    sessionId: sessionId,
    configuration: configuration,
    onIntrinsicSizeChanged: onIntrinsicSizeChanged,
  );
  return sessionId;
}

void updateInlineNuxSessionCallbacks(
  String sessionId, {
  required Map<NuxExternKey, NuxExternHandler> sendHandlers,
  required Map<NuxExternKey, NuxExternHandler> sourceHandlers,
  required bool useDefaultAppAdapter,
  required NuxStoreConfig store,
  required void Function(NuxOutcome outcome)? onOutcome,
  void Function(Size size)? onIntrinsicSizeChanged,
}) {
  Nux._coordinator.updateCallbacks(
    sessionId,
    sendHandlers: sendHandlers,
    sourceHandlers: sourceHandlers,
    useDefaultAppAdapter: useDefaultAppAdapter,
    store: store,
    onOutcome: onOutcome,
    onIntrinsicSizeChanged: onIntrinsicSizeChanged,
  );
}

Future<void> updateInlineNuxResources(
  String sessionId,
  Map<String, NuxValue> resources,
) async {
  if (resources.isEmpty) return;
  final platform = Nux._coordinator.ensureBound();
  await Nux._translate(() => platform.nuxUpdateResources(sessionId, resources));
}

Future<void> setInlineNuxColorScheme(
  String sessionId,
  NuxColorSchemeMode colorScheme,
) async {
  final platform = Nux._coordinator.ensureBound();
  await Nux._translate(() => platform.nuxSetColorScheme(sessionId, colorScheme));
}

Future<void> updateInlineNuxHandlers(
  String sessionId, {
  required List<NuxExternKey> sendKeys,
  required List<NuxExternKey> sourceKeys,
  required bool useDefaultAppAdapter,
  required String storeMode,
}) async {
  final platform = Nux._coordinator.ensureBound();
  await Nux._translate(
    () => platform.nuxUpdateHandlers(
      sessionId,
      sendKeys: sendKeys,
      sourceKeys: sourceKeys,
      useDefaultAppAdapter: useDefaultAppAdapter,
      storeMode: storeMode,
    ),
  );
}

Future<void> dismissInlineNuxSession(String sessionId, {String? reason}) async {
  final platform = Nux._coordinator.ensureBound();
  await Nux._translate(() => platform.nuxDismiss(sessionId, reason: reason));
}

Future<bool> handleInlineNuxBackPress(String sessionId) async {
  final platform = Nux._coordinator.ensureBound();
  return Nux._translate(() => platform.nuxHandleBackPress(sessionId));
}

Future<void> disposeInlineNuxSession(String sessionId) async {
  Nux._coordinator.unregister(sessionId);
  if (!NuxieFlutterPlatform.isRegistered) return;
  try {
    await NuxieFlutterPlatform.instance.nuxDisposeView(sessionId);
  } catch (_) {
    // View teardown during engine detach or test teardown is best-effort.
  }
}
