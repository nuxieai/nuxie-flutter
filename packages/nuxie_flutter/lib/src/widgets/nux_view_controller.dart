import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

import '../core/nux.dart';

/// Internal per-session bridge owned by [NuxView] that buffers imperative and
/// reactive updates until the native platform view is created and serializes
/// buffered and live dispatches in strict order.
final class InlineNuxViewBinding {
  InlineNuxViewBinding(this.sessionId, {this.onCreatedChanged});

  final String sessionId;
  final VoidCallback? onCreatedChanged;
  bool _created = false;
  bool _flushing = false;
  bool _disposed = false;
  Future<void> _liveQueue = Future<void>.value();

  final Map<String, NuxValue> _pendingResources = {};
  NuxColorSchemeMode? _pendingColorScheme;
  _PendingHandlerUpdate? _pendingHandlers;
  bool _pendingDismiss = false;
  String? _pendingDismissReason;
  final List<Completer<void>> _dismissWaiters = [];
  final ValueNotifier<Size?> intrinsicSize = ValueNotifier<Size?>(null);

  bool get isCreated => _created && !_disposed;

  void reportIntrinsicSize(Size size) {
    if (_disposed) return;
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    if (intrinsicSize.value == size) return;
    intrinsicSize.value = size;
  }

  Future<T> _enqueueLive<T>(Future<T> Function() action) {
    final previous = _liveQueue;
    final completer = Completer<T>();
    _liveQueue = completer.future.then((_) {}, onError: (Object _) {});
    unawaited(
      previous.then((_) async {
        if (_disposed) {
          completer.completeError(
            const NuxieException(
              code: 'viewDisposed',
              message: 'NuxView was disposed before the operation ran.',
            ),
          );
          return;
        }
        try {
          completer.complete(await action());
        } catch (error, stackTrace) {
          completer.completeError(error, stackTrace);
        }
      }),
    );
    return completer.future;
  }

  Future<void> updateResources(Map<String, NuxValue> resources) async {
    if (_disposed || resources.isEmpty) return;
    if (!_created || _flushing) {
      _pendingResources.addAll(resources);
      return;
    }
    final snapshot = Map<String, NuxValue>.from(resources);
    await _enqueueLive(() => updateInlineNuxResources(sessionId, snapshot));
  }

  Future<void> setColorScheme(NuxColorSchemeMode colorScheme) async {
    if (_disposed) return;
    if (!_created || _flushing) {
      _pendingColorScheme = colorScheme;
      return;
    }
    await _enqueueLive(() => setInlineNuxColorScheme(sessionId, colorScheme));
  }

  Future<void> updateHandlers({
    required List<NuxExternKey> sendKeys,
    required List<NuxExternKey> sourceKeys,
    required bool useDefaultAppAdapter,
    required String storeMode,
  }) async {
    if (_disposed) return;
    if (!_created || _flushing) {
      _pendingHandlers = _PendingHandlerUpdate(
        sendKeys: sendKeys,
        sourceKeys: sourceKeys,
        useDefaultAppAdapter: useDefaultAppAdapter,
        storeMode: storeMode,
      );
      return;
    }
    await _enqueueLive(
      () => updateInlineNuxHandlers(
        sessionId,
        sendKeys: sendKeys,
        sourceKeys: sourceKeys,
        useDefaultAppAdapter: useDefaultAppAdapter,
        storeMode: storeMode,
      ),
    );
  }

  Future<void> dismiss({String? reason}) async {
    if (_disposed) {
      throw const NuxieException(
        code: 'dismissCancelled',
        message: 'NuxView was already disposed before dismissal could run.',
      );
    }
    if (!_created || _flushing) {
      _pendingDismiss = true;
      _pendingDismissReason = reason;
      final waiter = Completer<void>();
      _dismissWaiters.add(waiter);
      return waiter.future;
    }
    await _enqueueLive(() => dismissInlineNuxSession(sessionId, reason: reason));
  }

  Future<bool> handleBackPress() async {
    if (_disposed || !_created) return false;
    return handleInlineNuxBackPress(sessionId);
  }

  Future<void> markPlatformViewCreated() async {
    if (_disposed || _created || _flushing) return;
    _flushing = true;
    try {
      while (!_disposed) {
        if (_pendingResources.isNotEmpty) {
          final resources = Map<String, NuxValue>.from(_pendingResources);
          _pendingResources.clear();
          try {
            await updateInlineNuxResources(sessionId, resources);
          } catch (error, stackTrace) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                library: 'nuxie_flutter',
                context: ErrorDescription(
                  'while flushing buffered NuxView resources',
                ),
              ),
            );
          }
          continue;
        }
        if (_pendingColorScheme != null) {
          final colorScheme = _pendingColorScheme!;
          _pendingColorScheme = null;
          try {
            await setInlineNuxColorScheme(sessionId, colorScheme);
          } catch (error, stackTrace) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                library: 'nuxie_flutter',
                context: ErrorDescription(
                  'while flushing buffered NuxView colorScheme',
                ),
              ),
            );
          }
          continue;
        }
        if (_pendingHandlers != null) {
          final handlers = _pendingHandlers!;
          _pendingHandlers = null;
          try {
            await updateInlineNuxHandlers(
              sessionId,
              sendKeys: handlers.sendKeys,
              sourceKeys: handlers.sourceKeys,
              useDefaultAppAdapter: handlers.useDefaultAppAdapter,
              storeMode: handlers.storeMode,
            );
          } catch (error, stackTrace) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                library: 'nuxie_flutter',
                context: ErrorDescription(
                  'while flushing buffered NuxView handlers',
                ),
              ),
            );
          }
          continue;
        }
        if (_pendingDismiss) {
          final dismissReason = _pendingDismissReason;
          final waiters = List<Completer<void>>.from(_dismissWaiters);
          _pendingDismiss = false;
          _pendingDismissReason = null;
          _dismissWaiters.clear();
          try {
            await dismissInlineNuxSession(sessionId, reason: dismissReason);
            for (final waiter in waiters) {
              if (!waiter.isCompleted) waiter.complete();
            }
          } catch (error, stackTrace) {
            for (final waiter in waiters) {
              if (!waiter.isCompleted) waiter.completeError(error, stackTrace);
            }
          }
          continue;
        }
        break;
      }
    } finally {
      _flushing = false;
      if (!_disposed) {
        _created = true;
        onCreatedChanged?.call();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pendingResources.clear();
    _pendingColorScheme = null;
    _pendingHandlers = null;
    _pendingDismiss = false;
    _pendingDismissReason = null;
    final waiters = List<Completer<void>>.from(_dismissWaiters);
    _dismissWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(
          const NuxieException(
            code: 'dismissCancelled',
            message: 'NuxView was disposed before the pending dismissal could run.',
          ),
        );
      }
    }
    intrinsicSize.dispose();
  }
}

final class _PendingHandlerUpdate {
  const _PendingHandlerUpdate({
    required this.sendKeys,
    required this.sourceKeys,
    required this.useDefaultAppAdapter,
    required this.storeMode,
  });

  final List<NuxExternKey> sendKeys;
  final List<NuxExternKey> sourceKeys;
  final bool useDefaultAppAdapter;
  final String storeMode;
}

/// Imperative controller optionally attached to an inline [NuxView] widget.
final class NuxViewController {
  InlineNuxViewBinding? _binding;
  final ValueNotifier<Size?> _intrinsicSize = ValueNotifier<Size?>(null);

  /// Whether this controller is currently attached to a mounted [NuxView].
  bool get isAttached => _binding != null;

  /// Latest intrinsic size reported by the mounted native inline view, or `null`
  /// before the first layout measurement or while detached.
  ValueListenable<Size?> get intrinsicSize => _intrinsicSize;

  void _syncIntrinsicSize() {
    _intrinsicSize.value = _binding?.intrinsicSize.value;
  }

  /// Reactively updates host-supplied `resource client` values on the mounted view.
  Future<void> updateResources(Map<String, NuxValue> resources) async {
    final binding = _binding;
    if (binding == null || resources.isEmpty) return;
    await binding.updateResources(resources);
  }

  /// Convenience helper updating a single host-supplied `resource client` value.
  Future<void> setResource(String name, NuxValue value) =>
      updateResources({name: value});

  /// Updates the color scheme override on the mounted view.
  Future<void> setColorScheme(NuxColorSchemeMode colorScheme) async {
    final binding = _binding;
    if (binding == null) return;
    await binding.setColorScheme(colorScheme);
  }

  /// Programmatically dismisses the active inline Experience and retires any
  /// persisted checkpoint.
  Future<void> dismiss({String? reason}) async {
    final binding = _binding;
    if (binding == null) return;
    await binding.dismiss(reason: reason);
  }

  /// Forwards an Android Back press to the embedded Experience; returns `true`
  /// when the Experience consumed the Back navigation.
  Future<bool> handleBackPress() async {
    final binding = _binding;
    if (binding == null) return false;
    return binding.handleBackPress();
  }
}

void attachNuxViewController(
  NuxViewController? controller,
  InlineNuxViewBinding binding,
) {
  if (controller == null) return;
  if (identical(controller._binding, binding)) return;
  controller._binding?.intrinsicSize.removeListener(controller._syncIntrinsicSize);
  controller._binding = binding;
  binding.intrinsicSize.addListener(controller._syncIntrinsicSize);
  controller._syncIntrinsicSize();
}

void detachNuxViewController(
  NuxViewController? controller,
  String? sessionId,
) {
  if (controller == null) return;
  if (sessionId == null || controller._binding?.sessionId == sessionId) {
    controller._binding?.intrinsicSize.removeListener(
      controller._syncIntrinsicSize,
    );
    controller._binding = null;
    controller._intrinsicSize.value = null;
  }
}
