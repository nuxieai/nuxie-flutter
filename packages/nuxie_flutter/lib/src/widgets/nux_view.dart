import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

import 'nux_view_controller.dart';
import '../core/nux.dart';

/// Inline Flutter widget embedding a standalone Nux Experience directly inside
/// the widget tree (`UiKitView` wrapping `NuxViewController` on iOS;
/// `AndroidView` wrapping `NuxSurfaceView` on Android) with zero Nuxie Cloud
/// dependency and zero `Nuxie.instance.configure` requirement.
class NuxView extends StatefulWidget {
  const NuxView({
    super.key,
    required this.source,
    this.resources = const {},
    this.startEvent,
    this.startArguments = const {},
    this.presentationMode = NuxPresentationMode.automatic,
    this.colorScheme = NuxColorSchemeMode.system,
    this.persistencePath,
    this.useDefaultAppAdapter = true,
    this.store = const NuxStoreConfig.nativeDefault(),
    this.sendHandlers = const {},
    this.sourceHandlers = const {},
    this.onOutcome,
    this.onIntrinsicSizeChanged,
    this.controller,
  });

  final NuxSource source;
  final Map<String, NuxValue> resources;
  final String? startEvent;
  final Map<String, NuxValue> startArguments;
  final NuxPresentationMode presentationMode;
  final NuxColorSchemeMode colorScheme;
  final String? persistencePath;
  final bool useDefaultAppAdapter;
  final NuxStoreConfig store;
  final Map<NuxExternKey, NuxExternHandler> sendHandlers;
  final Map<NuxExternKey, NuxExternHandler> sourceHandlers;
  final void Function(NuxOutcome outcome)? onOutcome;
  final void Function(Size size)? onIntrinsicSizeChanged;
  final NuxViewController? controller;

  @override
  State<NuxView> createState() => _NuxViewState();
}

class _NuxViewState extends State<NuxView> {
  InlineNuxViewBinding? _binding;
  String? _creationParamsJson;
  bool _reportedUnsupported = false;
  bool _allowingRoutePop = false;
  bool _handlingBackPop = false;

  bool get _isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    _mountSession();
  }

  void _dispatchWidgetUpdate(Future<void> future, String description) {
    unawaited(
      future.catchError((Object error, StackTrace stackTrace) {
        if (error is NuxieException && error.code == 'viewDisposed') {
          return;
        }
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'nuxie_flutter',
            context: ErrorDescription(description),
          ),
        );
      }),
    );
  }

  Future<void> _handleAndroidRoutePop() async {
    if (_handlingBackPop || !mounted) return;
    final binding = _binding;
    if (binding == null || !binding.isCreated) return;
    _handlingBackPop = true;
    try {
      var consumed = false;
      try {
        consumed = await binding.handleBackPress();
      } catch (_) {
        consumed = false;
      }
      if (consumed || !mounted) return;
      setState(() {
        _allowingRoutePop = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final navigator = Navigator.maybeOf(context);
        final popped = navigator != null ? await navigator.maybePop() : false;
        if (!popped && mounted) {
          setState(() {
            _allowingRoutePop = false;
          });
          await SystemNavigator.pop();
        }
      });
    } finally {
      _handlingBackPop = false;
    }
  }

  @override
  void didUpdateWidget(covariant NuxView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      detachNuxViewController(oldWidget.controller, _binding?.sessionId);
    }

    if (!_isSupported) {
      return;
    }

    final needsRemount =
        _binding == null ||
        oldWidget.source != widget.source ||
        oldWidget.startEvent != widget.startEvent ||
        !mapEquals(oldWidget.startArguments, widget.startArguments) ||
        oldWidget.presentationMode != widget.presentationMode ||
        oldWidget.persistencePath != widget.persistencePath;

    if (needsRemount) {
      final previous = _binding;
      if (previous != null) {
        detachNuxViewController(widget.controller, previous.sessionId);
        previous.dispose();
        unawaited(disposeInlineNuxSession(previous.sessionId));
      }
      _allowingRoutePop = false;
      _mountSession();
      return;
    }

    final binding = _binding!;
    final sessionId = binding.sessionId;
    attachNuxViewController(widget.controller, binding);
    updateInlineNuxSessionCallbacks(
      sessionId,
      sendHandlers: widget.sendHandlers,
      sourceHandlers: widget.sourceHandlers,
      useDefaultAppAdapter: widget.useDefaultAppAdapter,
      store: widget.store,
      onOutcome: widget.onOutcome,
      onIntrinsicSizeChanged: (size) {
        binding.reportIntrinsicSize(size);
        if (mounted) {
          widget.onIntrinsicSizeChanged?.call(size);
        }
      },
    );

    if (!mapEquals(oldWidget.resources, widget.resources)) {
      _dispatchWidgetUpdate(
        binding.updateResources(widget.resources),
        'while updating NuxView resources',
      );
    }
    if (oldWidget.colorScheme != widget.colorScheme) {
      _dispatchWidgetUpdate(
        binding.setColorScheme(widget.colorScheme),
        'while updating NuxView colorScheme',
      );
    }
    final handlersChanged =
        !setEquals(
          oldWidget.sendHandlers.keys.toSet(),
          widget.sendHandlers.keys.toSet(),
        ) ||
        !setEquals(
          oldWidget.sourceHandlers.keys.toSet(),
          widget.sourceHandlers.keys.toSet(),
        ) ||
        oldWidget.useDefaultAppAdapter != widget.useDefaultAppAdapter ||
        oldWidget.store.wireMode != widget.store.wireMode;
    if (handlersChanged) {
      _dispatchWidgetUpdate(
        binding.updateHandlers(
          sendKeys: widget.sendHandlers.keys.toList(growable: false),
          sourceKeys: widget.sourceHandlers.keys.toList(growable: false),
          useDefaultAppAdapter: widget.useDefaultAppAdapter,
          storeMode: widget.store.wireMode,
        ),
        'while updating NuxView handlers',
      );
    }
  }

  void _mountSession() {
    if (!_isSupported) {
      _binding = null;
      _creationParamsJson = null;
      if (!_reportedUnsupported) {
        _reportedUnsupported = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          widget.onOutcome?.call(
            const NuxOutcome.failed(
              code: 'unsupportedPlatform',
              message: 'NuxView supports Flutter on iOS and Android.',
            ),
          );
        });
      }
      return;
    }

    final configuration = NuxConfiguration(
      resources: widget.resources,
      startEvent: widget.startEvent,
      startArguments: widget.startArguments,
      presentationMode: widget.presentationMode,
      colorScheme: widget.colorScheme,
      persistencePath: widget.persistencePath,
      useDefaultAppAdapter: widget.useDefaultAppAdapter,
      store: widget.store,
      sendHandlers: widget.sendHandlers,
      sourceHandlers: widget.sourceHandlers,
      onOutcome: widget.onOutcome,
    );
    late final InlineNuxViewBinding binding;
    final sessionId = registerInlineNuxSession(
      configuration: configuration,
      onIntrinsicSizeChanged: (size) {
        binding.reportIntrinsicSize(size);
        if (mounted) {
          widget.onIntrinsicSizeChanged?.call(size);
        }
      },
    );
    final payload = NuxSessionStartPayload(
      sessionId: sessionId,
      source: widget.source,
      configuration: configuration,
    );
    binding = InlineNuxViewBinding(
      sessionId,
      onCreatedChanged: () {
        if (mounted) {
          setState(() {});
        }
      },
    );
    _binding = binding;
    _creationParamsJson = payload.toWireJsonString();
    attachNuxViewController(widget.controller, binding);
  }

  void _onPlatformViewCreated(String sessionId) {
    final binding = _binding;
    if (!mounted || binding == null || binding.sessionId != sessionId) return;
    unawaited(binding.markPlatformViewCreated());
  }

  @override
  void dispose() {
    final binding = _binding;
    if (binding != null) {
      detachNuxViewController(widget.controller, binding.sessionId);
      binding.dispose();
      unawaited(disposeInlineNuxSession(binding.sessionId));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final binding = _binding;
    final creationParams = _creationParamsJson;
    if (!_isSupported || binding == null || creationParams == null) {
      return const SizedBox.shrink();
    }
    final sessionId = binding.sessionId;

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UiKitView(
        key: ValueKey<String>(sessionId),
        viewType: nuxPlatformViewType,
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (_) => _onPlatformViewCreated(sessionId),
      );
    }

    return PopScope<Object?>(
      canPop: _allowingRoutePop || !binding.isCreated,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        unawaited(_handleAndroidRoutePop());
      },
      child: AndroidView(
        key: ValueKey<String>(sessionId),
        viewType: nuxPlatformViewType,
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (_) => _onPlatformViewCreated(sessionId),
      ),
    );
  }
}
