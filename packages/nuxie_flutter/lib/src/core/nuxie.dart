import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nuxie_flutter_native/nuxie_flutter_native.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

/// Lifecycle status of the [Nuxie] SDK connection.
enum NuxieStatus {
  unconfigured,
  configuring,
  configured,
  shuttingDown,
  error,
}

/// Point-in-time diagnostic report returned by [NuxieClient.diagnose].
@immutable
final class NuxieDiagnosticSnapshot {
  NuxieDiagnosticSnapshot({
    required this.sdkVersion,
    this.nativeVersion,
    this.contractVersion,
    required this.status,
    required this.configured,
    required this.featureState,
    this.distinctId,
    required this.featureCount,
    this.lastError,
    List<String> hints = const [],
  }) : hints = List.unmodifiable(hints);

  final String sdkVersion;
  final String? nativeVersion;
  final int? contractVersion;
  final NuxieStatus status;
  final bool configured;
  final FeatureState featureState;
  final String? distinctId;
  final int featureCount;
  final String? lastError;
  final List<String> hints;

  Map<String, Object?> toJson() => {
    'sdkVersion': sdkVersion,
    if (nativeVersion != null) 'nativeVersion': nativeVersion,
    if (contractVersion != null) 'contractVersion': contractVersion,
    'status': status.name,
    'configured': configured,
    'featureState': featureState.name,
    if (distinctId != null) 'distinctId': distinctId,
    'featureCount': featureCount,
    if (lastError != null) 'lastError': lastError,
    'hints': hints,
  };
}

abstract interface class NuxieClient {
  Future<void> configure(NuxieConfiguration configuration);
  bool get isConfigured;
  ValueListenable<NuxieStatus> get status;
  Stream<NuxieStatus> get statusStream;
  NuxieVersions get versions;
  ValueListenable<NuxieFeatureSnapshot> get features;
  ValueListenable<PreviewSessionState> get previewSession;
  Stream<PreviewSessionState> get previewSessionStream;
  Stream<NuxieAppAction> get appActions;
  Stream<WebClaimRedemptionResult> get webClaimRedemptions;
  Stream<WebFunnelException> get webClaimFailures;
  Future<NuxieDiagnosticSnapshot> diagnose();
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
  Future<bool> canHandlePreviewUrl(Object url);
  Future<NuxieDeepLinkResult?> handleDeepLink(
    Object url, {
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
  Future<RestoreResult> restorePurchases();
  Future<void> shutdown();
}

/// One process-owned native SDK connection. Subscribe before configuring.
final class Nuxie implements NuxieClient {
  Nuxie._();
  static final Nuxie instance = Nuxie._();
  NuxieFlutterPlatform? _platform;
  final _features = ValueNotifier(NuxieFeatureSnapshot.unknown());
  final _previewSession = ValueNotifier<PreviewSessionState>(
    const PreviewSessionState.inactive(),
  );
  final _previewSessionController =
      StreamController<PreviewSessionState>.broadcast();
  final _status = ValueNotifier<NuxieStatus>(NuxieStatus.unconfigured);
  final _statusController = StreamController<NuxieStatus>.broadcast();
  final _actions = StreamController<NuxieAppAction>.broadcast();
  final _webClaims = StreamController<WebClaimRedemptionResult>.broadcast();
  final _webClaimFailures = StreamController<WebFunnelException>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  NuxieConfiguration? _configuration;
  Future<void>? _configuring;
  Future<void>? _stopping;
  bool _configured = false;
  String? _session;
  int _revision = -1;
  int _identityGeneration = -1;
  int _identityTransitions = 0;
  int _previewEventSeq = 0;
  final List<({String url, String? claimQueryParameter})> _pendingDeepLinks = [];
  ({bool queued, String? claimQueryParameter})? _pendingIntent;
  Object? _lastError;
  NuxieVersions _versions = const NuxieVersions(wrapper: '0.15.0');
  @override
  bool get isConfigured => _configured;
  @override
  ValueListenable<NuxieStatus> get status => _status;
  @override
  Stream<NuxieStatus> get statusStream => _statusController.stream;
  @override
  NuxieVersions get versions => _versions;
  @override
  ValueListenable<NuxieFeatureSnapshot> get features => _features;
  @override
  ValueListenable<PreviewSessionState> get previewSession => _previewSession;
  @override
  Stream<PreviewSessionState> get previewSessionStream =>
      _previewSessionController.stream;
  @override
  Stream<NuxieAppAction> get appActions => _actions.stream;
  @override
  Stream<WebClaimRedemptionResult> get webClaimRedemptions => _webClaims.stream;
  @override
  Stream<WebFunnelException> get webClaimFailures => _webClaimFailures.stream;

  void _setStatus(NuxieStatus next) {
    if (_status.value == next) return;
    _status.value = next;
    if (!_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  void _setPreviewSession(PreviewSessionState next) {
    final previous = _previewSession.value;
    if (previous == next) return;
    final runtimeChanged = _isPreviewRuntimeTransition(previous, next);
    if (runtimeChanged) {
      _revision = -1;
      _identityGeneration = -1;
      _features.value = NuxieFeatureSnapshot.unknown();
    }
    _previewSession.value = next;
    if (!_previewSessionController.isClosed) {
      _previewSessionController.add(next);
    }
  }

  @override
  Future<NuxieDiagnosticSnapshot> diagnose() async {
    final hints = <String>[];
    final currentStatus = _status.value;
    final featureSnapshot = _features.value;
    String? distinctId;
    Object? recordedError = _lastError;

    final supportedPlatform =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
    if (!supportedPlatform) {
      hints.add(
        'Nuxie native SDK targets iOS and Android; current platform is unsupported.',
      );
    }

    if (!_configured) {
      switch (currentStatus) {
        case NuxieStatus.error:
          final errText = _formatError(recordedError) ?? 'unknown error';
          hints.add(
            'Configuration failed ($errText). Verify your platform API key and native setup, then retry configure().',
          );
        case NuxieStatus.configuring:
          hints.add(
            'Nuxie.configure() is in progress; await it before issuing SDK commands.',
          );
        case NuxieStatus.shuttingDown:
          hints.add(
            'Nuxie.shutdown() is in progress; wait for shutdown to finish before reconfiguring.',
          );
        case NuxieStatus.unconfigured:
        case NuxieStatus.configured:
          hints.add(
            'Call Nuxie.instance.configure(...) at app startup before triggering events or checking features.',
          );
      }
    } else {
      if (_stopping == null) {
        try {
          distinctId = await getDistinctId();
        } catch (error) {
          recordedError ??= error;
          hints.add(
            'Unable to read distinctId from the native bridge (${_formatError(error)}).',
          );
        }
      }
      if (featureSnapshot.state == FeatureState.unknown) {
        hints.add(
          'Feature state is unknown; wait for initial native profile sync or call refreshFeatures().',
        );
      } else if (featureSnapshot.state == FeatureState.reconciling) {
        hints.add(
          'Feature state is reconciling a recent purchase with server authority.',
        );
      }
      if (_configuration?.environment == NuxieEnvironment.development) {
        hints.add(
          'Running in NuxieEnvironment.development; switch to NuxieEnvironment.production for release builds.',
        );
      }
      if (recordedError != null) {
        hints.add('Last recorded SDK error: ${_formatError(recordedError)}.');
      }
    }

    return NuxieDiagnosticSnapshot(
      sdkVersion: _versions.wrapper,
      nativeVersion: _versions.native,
      contractVersion: _versions.contract,
      status: currentStatus,
      configured: _configured,
      featureState: featureSnapshot.state,
      distinctId: distinctId,
      featureCount: featureSnapshot.all.length,
      lastError: _formatError(recordedError),
      hints: hints,
    );
  }

  @override
  Future<void> configure(NuxieConfiguration configuration) {
    if (_stopping != null) {
      return Future.error(
        const NuxieException(
          code: 'shuttingDown',
          message: 'Wait for shutdown before configuring.',
        ),
      );
    }
    if (_configuration != null) {
      if (!_configuration!.equivalentTo(configuration)) {
        return Future.error(
          const NuxieException(
            code: 'alreadyConfigured',
            message: 'Configuration is immutable until shutdown.',
          ),
        );
      }
      return _configuring ?? Future.value();
    }
    if (kIsWeb ||
        ![
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(defaultTargetPlatform)) {
      return Future.error(
        const NuxieException(
          code: 'unsupportedPlatform',
          message: 'Nuxie supports the main Flutter engine on iOS and Android.',
        ),
      );
    }
    final apiKey = defaultTargetPlatform == TargetPlatform.iOS
        ? configuration.apiKeys.ios
        : configuration.apiKeys.android;
    if (apiKey.trim().isEmpty) {
      return Future.error(
        const NuxieException(
          code: 'invalidConfiguration',
          message: 'The active platform API key is empty.',
        ),
      );
    }
    _configuration = configuration;
    _lastError = null;
    _setStatus(NuxieStatus.configuring);
    _configuring = _configure(configuration, apiKey);
    return _configuring!;
  }

  Future<void> _configure(
    NuxieConfiguration configuration,
    String apiKey,
  ) async {
    var nativeConfigured = false;
    try {
      // The platform singleton is a private test/implementation seam.
      if (!NuxieFlutterPlatform.isRegistered) registerNuxieFlutterNative();
      _platform = NuxieFlutterPlatform.instance;
      final platform = _platform!;
      final session = List.generate(
        24,
        (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      _session = session;
      _revision = -1;
      _identityGeneration = -1;
      _subscriptions.addAll([
        platform.featureSnapshots.listen((packet) {
          if (packet.session != _session ||
              _previewSession.value is PreviewSessionEnded ||
              packet.revision <= _revision ||
              packet.identityGeneration < _identityGeneration) {
            return;
          }
          _revision = packet.revision;
          _identityGeneration = packet.identityGeneration;
          _features.value = packet.value;
        }, onError: _featuresError),
        platform.previewSessionStates.listen((packet) {
          if (packet.session != _session) return;
          _previewEventSeq++;
          _setPreviewSession(packet.value);
        }, onError: _previewSessionController.addError),
        platform.appActions.listen(_actions.add, onError: _actions.addError),
        platform.webClaimRedemptions.listen((packet) {
          if (!_configured ||
              _stopping != null ||
              _identityTransitions > 0 ||
              packet.session != _session ||
              packet.identityGeneration < _identityGeneration) {
            return;
          }
          _webClaims.add(packet.value);
        }, onError: _webClaims.addError),
        platform.webClaimFailures.listen((packet) {
          if (!_configured ||
              _stopping != null ||
              _identityTransitions > 0 ||
              packet.session != _session ||
              packet.identityGeneration < _identityGeneration) {
            return;
          }
          _webClaimFailures.add(packet.error);
        }, onError: _webClaimFailures.addError),
        platform.purchaseRequests.listen((request) {
          unawaited(_purchase(platform, session, configuration, request));
        }),
        platform.restoreRequests.listen((request) {
          unawaited(_restore(platform, session, configuration, request));
        }),
      ]);
      _versions = await _translate(
        () => platform.configure(
          apiKey: apiKey,
          options: configuration,
          usingPurchaseController: configuration.billing is ExternalBilling,
          wrapperVersion: '0.15.0',
          session: session,
        ),
      );
      nativeConfigured = true;
      if (_versions.contract != 5) {
        throw const NuxieException(
          code: 'incompatibleNativeContract',
          message: 'Native bridge version must be 5.',
        );
      }
      _configured = true;
      _lastError = null;
      _setStatus(NuxieStatus.configured);
      final pendingLinks = List<({String url, String? claimQueryParameter})>.of(
        _pendingDeepLinks,
      );
      final pendingIntent = _pendingIntent;
      _pendingDeepLinks.clear();
      _pendingIntent = null;
      if (pendingLinks.isNotEmpty) {
        unawaited(_drainPendingDeepLinks(pendingLinks, session));
      } else if (pendingIntent != null && pendingIntent.queued) {
        unawaited(_drainPendingIntent(pendingIntent.claimQueryParameter, session));
      }
    } catch (error) {
      if (nativeConfigured) {
        try {
          await _platform!.shutdown();
        } catch (_) {
          // Preserve the setup failure; native shutdown can also lose its channel.
        }
      }
      await _unbind();
      _configuration = null;
      _lastError = error;
      _setStatus(NuxieStatus.error);
      rethrow;
    } finally {
      _configuring = null;
    }
  }

  void _featuresError(Object error, StackTrace stack) {
    _lastError = error;
    // A malformed native snapshot cannot remain an apparent access grant.
    _features.value = NuxieFeatureSnapshot.unknown();
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'nuxie_flutter',
        context: ErrorDescription('decoding native Feature state'),
      ),
    );
  }

  Future<void> _purchase(
    NuxieFlutterPlatform platform,
    String session,
    NuxieConfiguration configuration,
    NuxiePurchaseRequest request,
  ) async {
    PurchaseResult result;
    try {
      final billing = configuration.billing;
      result = billing is ExternalBilling
          ? await billing.controller.purchase(request.product)
          : const PurchaseResult.failed('purchaseControllerUnavailable');
    } catch (_) {
      result = const PurchaseResult.failed('purchaseControllerFailed');
    }
    if (_session == session) {
      try {
        await platform.completePurchase(request.requestId, result);
      } catch (_) {
        /* Native watchdog settles a disconnected callback. */
      }
    }
  }

  Future<void> _restore(
    NuxieFlutterPlatform platform,
    String session,
    NuxieConfiguration configuration,
    NuxieRestoreRequest request,
  ) async {
    RestoreResult result;
    try {
      final billing = configuration.billing;
      result = billing is ExternalBilling
          ? await billing.controller.restorePurchases()
          : const RestoreResult.failed('purchaseControllerUnavailable');
    } catch (_) {
      result = const RestoreResult.failed('purchaseControllerFailed');
    }
    if (_session == session) {
      try {
        await platform.completeRestore(request.requestId, result);
      } catch (_) {
        /* Native watchdog settles a disconnected callback. */
      }
    }
  }

  Future<T> _call<T>(Future<T> Function(NuxieFlutterPlatform) action) async {
    if (!_configured || _stopping != null) {
      throw const NuxieException(
        code: 'notConfigured',
        message: 'Configure Nuxie before issuing commands.',
      );
    }
    return _translate(() => action(_platform!));
  }

  Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      final details = error.details;
      if (details is Map && details['isWebFunnelError'] == true) {
        final rawCode = details['code'];
        final rawMessage = details['message'];
        final rawStatus = details['statusCode'];
        final rawManageUrl = details['manageUrl'];
        final rawRetryAfter = details['retryAfterMs'];
        final translated = WebFunnelException(
          code: rawCode is String && rawCode.isNotEmpty ? rawCode : error.code,
          message: rawMessage is String && rawMessage.isNotEmpty
              ? rawMessage
              : (error.message ?? 'Web funnel operation failed.'),
          statusCode: rawStatus is num ? rawStatus.toInt() : null,
          manageUrl: rawManageUrl is String && rawManageUrl.isNotEmpty
              ? rawManageUrl
              : null,
          retryAfterMs: rawRetryAfter is num ? rawRetryAfter.toInt() : null,
          isRetryable: details['isRetryable'] == true,
        );
        _lastError = translated;
        throw translated;
      }
      final translated = NuxieException(
        code: error.code,
        message: error.message ?? 'Native SDK call failed.',
      );
      _lastError = translated;
      throw translated;
    } on MissingPluginException {
      const translated = NuxieException(
        code: 'nativeUnavailable',
        message: 'Rebuild the iOS or Android app with the native plugin.',
      );
      _lastError = translated;
      throw translated;
    }
  }

  @override
  Future<void> identify(
    String distinctId, {
    Map<String, Object?>? userProperties,
    Map<String, Object?>? userPropertiesSetOnce,
  }) async {
    _identityTransitions++;
    try {
      await _call(
        (p) => p.identify(
          _name(distinctId),
          userProperties: _json(userProperties),
          userPropertiesSetOnce: _json(userPropertiesSetOnce),
        ),
      );
    } finally {
      _identityTransitions--;
    }
  }

  @override
  Future<void> reset() async {
    _identityTransitions++;
    try {
      await _call((p) => p.reset());
    } finally {
      _identityTransitions--;
    }
  }
  @override
  Future<String> getDistinctId() => _call((p) => p.getDistinctId());
  @override
  Future<String> getAnonymousId() => _call((p) => p.getAnonymousId());
  @override
  Future<bool> getIsIdentified() => _call((p) => p.getIsIdentified());

  /// Acknowledges invocation, not durable capture or Experience presentation.
  @override
  Future<void> trigger(String event, {Map<String, Object?>? properties}) =>
      _call((p) {
        if (event.startsWith(r'$')) {
          throw ArgumentError.value(event, 'event', 'Reserved SDK name');
        }
        return p.trigger(_name(event), properties: _json(properties));
      });
  @override
  Future<void> dismiss() => _call((p) => p.dismiss());
  @override
  Future<bool> navigate(String url) => _call((p) => p.navigate(_name(url)));

  @override
  Future<bool> canHandleWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) async {
    if (url.trim().isEmpty) return false;
    final param = claimQueryParameter == null
        ? null
        : _name(claimQueryParameter);
    if (!NuxieFlutterPlatform.isRegistered) {
      if (kIsWeb ||
          ![
            TargetPlatform.iOS,
            TargetPlatform.android,
          ].contains(defaultTargetPlatform)) {
        return false;
      }
      registerNuxieFlutterNative();
    }
    return _translate(
      () => NuxieFlutterPlatform.instance.canHandleWebClaimUrl(
        url,
        claimQueryParameter: param,
      ),
    );
  }

  @override
  Future<bool> canHandlePreviewUrl(Object url) async {
    final normalized = _uriOrUrlString(url, 'url').trim();
    if (normalized.isEmpty) return false;
    if (!NuxieFlutterPlatform.isRegistered) {
      if (kIsWeb ||
          ![
            TargetPlatform.iOS,
            TargetPlatform.android,
          ].contains(defaultTargetPlatform)) {
        return false;
      }
      registerNuxieFlutterNative();
    }
    return _translate(
      () => NuxieFlutterPlatform.instance.canHandlePreviewUrl(normalized),
    );
  }

  static const int _maxPendingDeepLinks = 16;

  Future<void> _drainPendingDeepLinks(
    List<({String url, String? claimQueryParameter})> pending,
    String expectedSession,
  ) async {
    for (final item in pending) {
      if (!_configured || _stopping != null || _session != expectedSession) {
        return;
      }
      try {
        await handleDeepLink(
          item.url,
          claimQueryParameter: item.claimQueryParameter,
        );
      } catch (error) {
        _lastError = error;
      }
    }
  }

  Future<void> _drainPendingIntent(
    String? claimQueryParameter,
    String expectedSession,
  ) async {
    if (!_configured || _stopping != null || _session != expectedSession) {
      return;
    }
    try {
      await handleIntent(claimQueryParameter: claimQueryParameter);
    } catch (error) {
      _lastError = error;
    }
  }

  @override
  Future<NuxieDeepLinkResult?> handleDeepLink(
    Object url, {
    String? claimQueryParameter,
  }) async {
    final normalized = _name(_uriOrUrlString(url, 'url'));
    final param = claimQueryParameter == null
        ? null
        : _name(claimQueryParameter);
    if (_stopping != null) return null;
    if (!_configured) {
      final alreadyQueued = _pendingDeepLinks.any(
        (item) => item.url == normalized && item.claimQueryParameter == param,
      );
      if (!alreadyQueued && _pendingDeepLinks.length < _maxPendingDeepLinks) {
        _pendingDeepLinks.add((url: normalized, claimQueryParameter: param));
      }
      _pendingIntent = null;
      return null;
    }
    final startSeq = _previewEventSeq;
    final startSession = _session;
    final result = await _call(
      (p) => p.handleDeepLink(normalized, claimQueryParameter: param),
    );
    if (result is PreviewDeepLinkResult &&
        _previewEventSeq == startSeq &&
        _configured &&
        _stopping == null &&
        _session == startSession) {
      _setPreviewSession(PreviewSessionState.active(result.session));
    }
    return result;
  }

  @override
  Future<NuxieDeepLinkResult?> handleIntent({
    String? claimQueryParameter,
  }) async {
    final param = claimQueryParameter == null
        ? null
        : _name(claimQueryParameter);
    if (_stopping != null) return null;
    if (!_configured) {
      if (_pendingDeepLinks.isEmpty) {
        _pendingIntent = (queued: true, claimQueryParameter: param);
      }
      return null;
    }
    final startSeq = _previewEventSeq;
    final startSession = _session;
    final result = await _call(
      (p) => p.handleIntent(claimQueryParameter: param),
    );
    if (result is PreviewDeepLinkResult &&
        _previewEventSeq == startSeq &&
        _configured &&
        _stopping == null &&
        _session == startSession) {
      _setPreviewSession(PreviewSessionState.active(result.session));
    }
    return result;
  }

  @override
  Future<PreviewSession> startPreviewSession(
    String token, {
    String? deviceName,
  }) async {
    final normalizedToken = _name(token);
    final normalizedDeviceName = deviceName == null ? null : _name(deviceName);
    final startSeq = _previewEventSeq;
    final startSession = _session;
    final session = await _call(
      (p) => p.startPreviewSession(
        normalizedToken,
        deviceName: normalizedDeviceName,
      ),
    );
    if (_previewEventSeq == startSeq &&
        _configured &&
        _stopping == null &&
        _session == startSession) {
      _setPreviewSession(PreviewSessionState.active(session));
    }
    return session;
  }

  @override
  Future<PreviewSession> resetPreviewSession({bool resetClock = true}) async {
    final startSeq = _previewEventSeq;
    final startSession = _session;
    final session = await _call(
      (p) => p.resetPreviewSession(resetClock: resetClock),
    );
    if (_previewEventSeq == startSeq &&
        _configured &&
        _stopping == null &&
        _session == startSession) {
      _setPreviewSession(PreviewSessionState.active(session));
    }
    return session;
  }

  @override
  Future<void> exitPreviewSession() async {
    final startSeq = _previewEventSeq;
    final startSession = _session;
    await _call((p) => p.exitPreviewSession());
    if (_previewEventSeq == startSeq &&
        _configured &&
        _stopping == null &&
        _session == startSession) {
      _setPreviewSession(const PreviewSessionState.inactive());
    }
  }

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimUrl(
    String url, {
    String? claimQueryParameter,
  }) => _call(
    (p) => p.redeemWebClaimUrl(
      _name(url),
      claimQueryParameter: claimQueryParameter == null
          ? null
          : _name(claimQueryParameter),
    ),
  );

  @override
  Future<WebClaimRedemptionResult> redeemWebClaimToken(String token) =>
      _call((p) => p.redeemWebClaimToken(_name(token)));

  @override
  Future<WebSession> prepareWebSession(WebSessionRequest request) =>
      _call((p) => p.prepareWebSession(_validatedWebSessionRequest(request)));

  @override
  Future<void> openWebSession(WebSession session) =>
      _call((p) => p.openWebSession(_validatedWebSession(session)));

  @override
  Future<WebSession> openWebSessionFromRequest(WebSessionRequest request) =>
      _call(
        (p) =>
            p.openWebSessionFromRequest(_validatedWebSessionRequest(request)),
      );

  @override
  Future<WebSessionStatus> getWebSessionStatus(String sessionId) =>
      _call((p) => p.getWebSessionStatus(_name(sessionId)));

  @override
  Future<void> reconcilePendingWebSession() =>
      _call((p) => p.reconcilePendingWebSession());
  @override
  Future<FeatureAccess> hasFeature(
    String featureId, {
    int requiredBalance = 1,
    bool refresh = false,
  }) => _call(
    (p) => p.hasFeature(
      _name(featureId),
      requiredBalance: _positiveInt(requiredBalance, 'requiredBalance'),
      refresh: refresh,
    ),
  );
  @override
  Future<SpendResult> spendFeature(
    String featureId, {
    int amount = 1,
    String? operation,
  }) => _call(
    (p) => p.spendFeature(
      _name(featureId),
      amount: _positiveInt(amount, 'amount'),
      operation: operation == null ? null : _name(operation),
    ),
  );
  @override
  Future<Map<String, FeatureAccess>> refreshFeatures() =>
      _call((p) => p.refreshFeatures());

  @override
  Future<RestoreResult> restorePurchases() =>
      _call((p) => p.restorePurchases());
  @override
  Future<void> shutdown() => _stopping ??= _shutdown();
  Future<void> _shutdown() async {
    _setStatus(NuxieStatus.shuttingDown);
    try {
      try {
        await _configuring;
      } catch (_) {
        return;
      }
      if (_configured) await _translate(() => _platform!.shutdown());
    } finally {
      _configured = false;
      _pendingDeepLinks.clear();
      _pendingIntent = null;
      await _unbind();
      _configuration = null;
      _versions = const NuxieVersions(wrapper: '0.15.0');
      _lastError = null;
      _stopping = null;
      _setStatus(NuxieStatus.unconfigured);
    }
  }

  Future<void> _unbind() async {
    _session = null;
    _revision = -1;
    _identityGeneration = -1;
    _previewEventSeq = 0;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _features.value = NuxieFeatureSnapshot.unknown();
    _setPreviewSession(const PreviewSessionState.inactive());
  }
}

bool _isPreviewRuntimeTransition(
  PreviewSessionState previous,
  PreviewSessionState next,
) {
  if (previous.runtimeType != next.runtimeType) return true;
  if (previous is PreviewSessionActive && next is PreviewSessionActive) {
    return previous.session.sessionId != next.session.sessionId ||
        previous.session.stateGeneration != next.session.stateGeneration;
  }
  return false;
}

String _uriOrUrlString(Object value, String name) {
  if (value is Uri) return value.toString();
  if (value is String) return value;
  throw ArgumentError.value(value, name, 'Must be a Uri or String');
}

String _name(String value) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, 'name', 'Must not be empty');
  }
  return value;
}

int _positiveInt(int value, String name) {
  if (value <= 0 || value > 2147483647) {
    throw ArgumentError.value(
      value,
      name,
      'Must be a positive 32-bit integer',
    );
  }
  return value;
}

const int _maxJsonDepth = 64;

Map<String, Object?>? _json(Map<String, Object?>? input) {
  Object? copy(Object? value, String path, Set<Object> ancestors, int depth) {
    if (depth > _maxJsonDepth) {
      throw ArgumentError(
        'Value at $path exceeds maximum nesting depth of $_maxJsonDepth',
      );
    }
    if (value == null || value is String || value is bool || value is int) {
      return value;
    }
    if (value is double && value.isFinite) return value;
    if (value is Map || value is List) {
      if (!ancestors.add(value)) throw ArgumentError('Cyclic value at $path');
      try {
        if (value is List) {
          return List<Object?>.unmodifiable([
            for (var i = 0; i < value.length; i++)
              copy(value[i], '$path[$i]', ancestors, depth + 1),
          ]);
        }
        return Map<String, Object?>.unmodifiable(
          (value as Map).map((key, v) {
            if (key is! String) throw ArgumentError('Non-string key at $path');
            return MapEntry(key, copy(v, '$path.$key', ancestors, depth + 1));
          }),
        );
      } finally {
        ancestors.remove(value);
      }
    }
    throw ArgumentError('Non-JSON value at $path');
  }

  return input == null
      ? null
      : copy(input, r'$', Set.identity(), 0) as Map<String, Object?>;
}

WebSessionRequest _validatedWebSessionRequest(WebSessionRequest request) {
  final authoredExperienceId = request.authoredExperienceId == null
      ? null
      : _name(request.authoredExperienceId!);
  final experienceId = request.experienceId == null
      ? null
      : _name(request.experienceId!);
  final experienceVersionId = request.experienceVersionId == null
      ? null
      : _name(request.experienceVersionId!);
  final targetRoute = request.targetRoute == null
      ? null
      : _name(request.targetRoute!);
  final productId = request.productId == null
      ? null
      : _name(request.productId!);
  final locale = request.locale == null ? null : _name(request.locale!);
  final customerEmail = request.customerEmail == null
      ? null
      : _name(request.customerEmail!);
  if (targetRoute == null && productId == null) {
    throw ArgumentError(
      'WebSessionRequest requires either targetRoute or productId.',
    );
  }
  if (targetRoute != null &&
      authoredExperienceId == null &&
      experienceId == null) {
    throw ArgumentError(
      'WebSessionRequest requires authoredExperienceId or experienceId when targetRoute is set.',
    );
  }
  Map<String, String>? cleanParams;
  if (request.targetParams != null && request.targetParams!.isNotEmpty) {
    cleanParams = <String, String>{};
    for (final entry in request.targetParams!.entries) {
      if (entry.key.isEmpty) {
        throw ArgumentError('targetParams keys must not be empty');
      }
      cleanParams[entry.key] = entry.value;
    }
  }
  final targetQuery =
      request.targetQuery == null || request.targetQuery!.isEmpty
      ? null
      : request.targetQuery;
  final persistedState = _json(request.persistedState);
  return WebSessionRequest(
    authoredExperienceId: authoredExperienceId,
    experienceId: experienceId,
    experienceVersionId: experienceVersionId,
    targetRoute: targetRoute,
    targetParams: cleanParams,
    targetQuery: targetQuery,
    persistedState: persistedState,
    productId: productId,
    locale: locale,
    customerEmail: customerEmail,
  );
}

WebSession _validatedWebSession(WebSession session) {
  final sessionId = _name(session.sessionId);
  final sessionUrl = _name(session.sessionUrl);
  if (session.expiresAtMs < 0) {
    throw ArgumentError.value(
      session.expiresAtMs,
      'expiresAtMs',
      'Must be non-negative',
    );
  }
  final precreatedStripeSessionId = session.precreatedStripeSessionId == null
      ? null
      : _name(session.precreatedStripeSessionId!);
  return WebSession(
    sessionId: sessionId,
    sessionUrl: sessionUrl,
    expiresAtMs: session.expiresAtMs,
    precreatedStripeSessionId: precreatedStripeSessionId,
  );
}

String? _formatError(Object? error) {
  if (error == null) return null;
  if (error is NuxieException) return '${error.code}: ${error.message}';
  return error.toString();
}
