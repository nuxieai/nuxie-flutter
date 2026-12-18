import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

/// Result returned by a host RevenueCat purchase callback or delegate.
@immutable
sealed class RevenueCatPurchaseOutcome {
  const RevenueCatPurchaseOutcome();

  const factory RevenueCatPurchaseOutcome.purchased() =
      RevenueCatPurchaseSucceeded;
  const factory RevenueCatPurchaseOutcome.cancelled() =
      RevenueCatPurchaseCancelled;
  const factory RevenueCatPurchaseOutcome.pending() = RevenueCatPurchasePending;
  const factory RevenueCatPurchaseOutcome.failed(String message) =
      RevenueCatPurchaseFailed;
}

final class RevenueCatPurchaseSucceeded extends RevenueCatPurchaseOutcome {
  const RevenueCatPurchaseSucceeded();
}

final class RevenueCatPurchaseCancelled extends RevenueCatPurchaseOutcome {
  const RevenueCatPurchaseCancelled();
}

final class RevenueCatPurchasePending extends RevenueCatPurchaseOutcome {
  const RevenueCatPurchasePending();
}

final class RevenueCatPurchaseFailed extends RevenueCatPurchaseOutcome {
  const RevenueCatPurchaseFailed(this.message);
  final String message;
}

/// Result returned by a host RevenueCat restore callback or delegate.
@immutable
sealed class RevenueCatRestoreOutcome {
  const RevenueCatRestoreOutcome();

  const factory RevenueCatRestoreOutcome.restored() =
      RevenueCatPurchasesRestored;
  const factory RevenueCatRestoreOutcome.noPurchases() =
      RevenueCatNoPurchasesToRestore;
  const factory RevenueCatRestoreOutcome.failed(String message) =
      RevenueCatRestoreFailed;

  /// Convenience factory mapping RevenueCat's active entitlement IDs to a
  /// restore outcome.
  factory RevenueCatRestoreOutcome.fromActiveEntitlements(
    Iterable<String> activeEntitlementIds,
  ) => activeEntitlementIds.isNotEmpty
      ? const RevenueCatRestoreOutcome.restored()
      : const RevenueCatRestoreOutcome.noPurchases();
}

final class RevenueCatPurchasesRestored extends RevenueCatRestoreOutcome {
  const RevenueCatPurchasesRestored();
}

final class RevenueCatNoPurchasesToRestore extends RevenueCatRestoreOutcome {
  const RevenueCatNoPurchasesToRestore();
}

final class RevenueCatRestoreFailed extends RevenueCatRestoreOutcome {
  const RevenueCatRestoreFailed(this.message);
  final String message;
}

/// Optional class-based delegate for [RevenueCatPurchaseController].
abstract interface class RevenueCatPurchaseDelegate {
  FutureOr<RevenueCatPurchaseOutcome> purchaseProduct(
    NuxieStoreProduct product,
  );
  FutureOr<RevenueCatRestoreOutcome> restorePurchases();
}

/// Zero-dependency [NuxiePurchaseController] adapter for RevenueCat
/// (`purchases_flutter`).
///
/// Pass lightweight callbacks (or a [RevenueCatPurchaseDelegate]) so your app
/// keeps full ownership of its `purchases_flutter` dependency version while
/// Nuxie normalizes cancellations, pending payments, missing product IDs, and
/// exceptions into canonical [PurchaseResult] and [RestoreResult] values.
final class RevenueCatPurchaseController implements NuxiePurchaseController {
  RevenueCatPurchaseController({
    required FutureOr<RevenueCatPurchaseOutcome> Function(
      NuxieStoreProduct product,
    )
    purchaseProduct,
    required FutureOr<RevenueCatRestoreOutcome> Function() restore,
    bool Function(Object error)? isUserCancelledError,
    bool Function(Object error)? isPaymentPendingError,
    String Function(Object error)? formatError,
  }) : _purchaseProduct = purchaseProduct,
       _restore = restore,
       _isUserCancelledError =
           isUserCancelledError ?? _defaultRevenueCatUserCancelled,
       _isPaymentPendingError =
           isPaymentPendingError ?? _defaultRevenueCatPaymentPending,
       _formatError = formatError ?? _defaultFormatError;

  factory RevenueCatPurchaseController.fromDelegate(
    RevenueCatPurchaseDelegate delegate, {
    bool Function(Object error)? isUserCancelledError,
    bool Function(Object error)? isPaymentPendingError,
    String Function(Object error)? formatError,
  }) => RevenueCatPurchaseController(
    purchaseProduct: delegate.purchaseProduct,
    restore: delegate.restorePurchases,
    isUserCancelledError: isUserCancelledError,
    isPaymentPendingError: isPaymentPendingError,
    formatError: formatError,
  );

  final FutureOr<RevenueCatPurchaseOutcome> Function(NuxieStoreProduct product)
  _purchaseProduct;
  final FutureOr<RevenueCatRestoreOutcome> Function() _restore;
  final bool Function(Object error) _isUserCancelledError;
  final bool Function(Object error) _isPaymentPendingError;
  final String Function(Object error) _formatError;

  @override
  Future<PurchaseResult> purchase(NuxieStoreProduct product) async {
    if (product.storeProductId.trim().isEmpty) {
      return const PurchaseResult.failed('Missing storeProductId.');
    }
    try {
      final outcome = await _purchaseProduct(product);
      return switch (outcome) {
        RevenueCatPurchaseSucceeded() => const PurchaseResult.purchased(),
        RevenueCatPurchaseCancelled() => const PurchaseResult.cancelled(),
        RevenueCatPurchasePending() => const PurchaseResult.pending(),
        RevenueCatPurchaseFailed(:final message) => PurchaseResult.failed(
          message.isEmpty ? 'RevenueCat purchase failed.' : message,
        ),
      };
    } catch (error) {
      if (_isUserCancelledError(error)) {
        return const PurchaseResult.cancelled();
      }
      if (_isPaymentPendingError(error)) {
        return const PurchaseResult.pending();
      }
      return PurchaseResult.failed(_formatError(error));
    }
  }

  @override
  Future<RestoreResult> restorePurchases() async {
    try {
      final outcome = await _restore();
      return switch (outcome) {
        RevenueCatPurchasesRestored() => const RestoreResult.restored(),
        RevenueCatNoPurchasesToRestore() => const RestoreResult.noPurchases(),
        RevenueCatRestoreFailed(:final message) => RestoreResult.failed(
          message.isEmpty ? 'RevenueCat restore failed.' : message,
        ),
      };
    } catch (error) {
      return RestoreResult.failed(_formatError(error));
    }
  }
}

/// Result returned by a host Superwall purchase callback or delegate.
@immutable
sealed class SuperwallPurchaseOutcome {
  const SuperwallPurchaseOutcome();

  const factory SuperwallPurchaseOutcome.purchased() =
      SuperwallPurchaseSucceeded;
  const factory SuperwallPurchaseOutcome.cancelled() =
      SuperwallPurchaseCancelled;
  const factory SuperwallPurchaseOutcome.pending() = SuperwallPurchasePending;
  const factory SuperwallPurchaseOutcome.failed(String message) =
      SuperwallPurchaseFailed;
}

final class SuperwallPurchaseSucceeded extends SuperwallPurchaseOutcome {
  const SuperwallPurchaseSucceeded();
}

final class SuperwallPurchaseCancelled extends SuperwallPurchaseOutcome {
  const SuperwallPurchaseCancelled();
}

final class SuperwallPurchasePending extends SuperwallPurchaseOutcome {
  const SuperwallPurchasePending();
}

final class SuperwallPurchaseFailed extends SuperwallPurchaseOutcome {
  const SuperwallPurchaseFailed(this.message);
  final String message;
}

/// Result returned by a host Superwall restore callback or delegate.
@immutable
sealed class SuperwallRestoreOutcome {
  const SuperwallRestoreOutcome();

  const factory SuperwallRestoreOutcome.restored() = SuperwallPurchasesRestored;
  const factory SuperwallRestoreOutcome.noPurchases() =
      SuperwallNoPurchasesToRestore;
  const factory SuperwallRestoreOutcome.failed(String message) =
      SuperwallRestoreFailed;
}

final class SuperwallPurchasesRestored extends SuperwallRestoreOutcome {
  const SuperwallPurchasesRestored();
}

final class SuperwallNoPurchasesToRestore extends SuperwallRestoreOutcome {
  const SuperwallNoPurchasesToRestore();
}

final class SuperwallRestoreFailed extends SuperwallRestoreOutcome {
  const SuperwallRestoreFailed(this.message);
  final String message;
}

/// Optional class-based delegate for [SuperwallPurchaseController].
abstract interface class SuperwallPurchaseDelegate {
  FutureOr<SuperwallPurchaseOutcome> purchaseProduct(NuxieStoreProduct product);
  FutureOr<SuperwallRestoreOutcome> restorePurchases();
}

/// Zero-dependency [NuxiePurchaseController] adapter for Superwall
/// (`superwallkit_flutter`).
///
/// Accepts either a unified [purchaseProduct] handler or platform-specific
/// [purchaseFromAppStore] / [purchaseFromGooglePlay] handlers matching
/// Superwall's Flutter purchase controller split.
final class SuperwallPurchaseController implements NuxiePurchaseController {
  SuperwallPurchaseController({
    FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
    purchaseProduct,
    FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
    purchaseFromAppStore,
    FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
    purchaseFromGooglePlay,
    required FutureOr<SuperwallRestoreOutcome> Function() restore,
    bool Function(Object error)? isUserCancelledError,
    bool Function(Object error)? isPaymentPendingError,
    String Function(Object error)? formatError,
  }) : _purchaseProduct = purchaseProduct,
       _purchaseFromAppStore = purchaseFromAppStore,
       _purchaseFromGooglePlay = purchaseFromGooglePlay,
       _restore = restore,
       _isUserCancelledError =
           isUserCancelledError ?? _defaultSuperwallUserCancelled,
       _isPaymentPendingError =
           isPaymentPendingError ?? _defaultSuperwallPaymentPending,
       _formatError = formatError ?? _defaultFormatError {
    if (_purchaseProduct == null &&
        _purchaseFromAppStore == null &&
        _purchaseFromGooglePlay == null) {
      throw ArgumentError(
        'Provide purchaseProduct or at least one of purchaseFromAppStore / purchaseFromGooglePlay.',
      );
    }
  }

  factory SuperwallPurchaseController.fromDelegate(
    SuperwallPurchaseDelegate delegate, {
    bool Function(Object error)? isUserCancelledError,
    bool Function(Object error)? isPaymentPendingError,
    String Function(Object error)? formatError,
  }) => SuperwallPurchaseController(
    purchaseProduct: delegate.purchaseProduct,
    restore: delegate.restorePurchases,
    isUserCancelledError: isUserCancelledError,
    isPaymentPendingError: isPaymentPendingError,
    formatError: formatError,
  );

  final FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
  _purchaseProduct;
  final FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
  _purchaseFromAppStore;
  final FutureOr<SuperwallPurchaseOutcome> Function(NuxieStoreProduct product)?
  _purchaseFromGooglePlay;
  final FutureOr<SuperwallRestoreOutcome> Function() _restore;
  final bool Function(Object error) _isUserCancelledError;
  final bool Function(Object error) _isPaymentPendingError;
  final String Function(Object error) _formatError;

  @override
  Future<PurchaseResult> purchase(NuxieStoreProduct product) async {
    if (product.storeProductId.trim().isEmpty) {
      return const PurchaseResult.failed('Missing storeProductId.');
    }
    final normalizedPlatform = product.platform.toLowerCase();
    final handler = switch (normalizedPlatform) {
      'ios' => _purchaseFromAppStore ?? _purchaseProduct,
      'android' => _purchaseFromGooglePlay ?? _purchaseProduct,
      _ => _purchaseProduct,
    };
    if (handler == null) {
      return PurchaseResult.failed(
        'No Superwall purchase handler configured for platform "${product.platform}".',
      );
    }
    try {
      final outcome = await handler(product);
      return switch (outcome) {
        SuperwallPurchaseSucceeded() => const PurchaseResult.purchased(),
        SuperwallPurchaseCancelled() => const PurchaseResult.cancelled(),
        SuperwallPurchasePending() => const PurchaseResult.pending(),
        SuperwallPurchaseFailed(:final message) => PurchaseResult.failed(
          message.isEmpty ? 'Superwall purchase failed.' : message,
        ),
      };
    } catch (error) {
      if (_isUserCancelledError(error)) {
        return const PurchaseResult.cancelled();
      }
      if (_isPaymentPendingError(error)) {
        return const PurchaseResult.pending();
      }
      return PurchaseResult.failed(_formatError(error));
    }
  }

  @override
  Future<RestoreResult> restorePurchases() async {
    try {
      final outcome = await _restore();
      return switch (outcome) {
        SuperwallPurchasesRestored() => const RestoreResult.restored(),
        SuperwallNoPurchasesToRestore() => const RestoreResult.noPurchases(),
        SuperwallRestoreFailed(:final message) => RestoreResult.failed(
          message.isEmpty ? 'Superwall restore failed.' : message,
        ),
      };
    } catch (error) {
      return RestoreResult.failed(_formatError(error));
    }
  }
}

bool _defaultRevenueCatUserCancelled(Object error) {
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    if (code == '1' ||
        code == 'purchase_cancelled' ||
        code == 'purchasecancellederror' ||
        code == 'user_cancelled') {
      return true;
    }
    final details = error.details;
    if (details is Map && details['userCancelled'] == true) {
      return true;
    }
  }
  return false;
}

bool _defaultRevenueCatPaymentPending(Object error) {
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    return code == '20' ||
        code == 'payment_pending' ||
        code == 'paymentpendingerror';
  }
  return false;
}

bool _defaultSuperwallUserCancelled(Object error) {
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    return code == 'cancelled' ||
        code == 'canceled' ||
        code == 'user_cancelled' ||
        code == 'purchase_cancelled';
  }
  return false;
}

bool _defaultSuperwallPaymentPending(Object error) {
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    return code == 'pending' || code == 'payment_pending';
  }
  return false;
}

String _defaultFormatError(Object error) {
  if (error is PlatformException) {
    final message = error.message;
    if (message != null && message.trim().isNotEmpty) {
      return message;
    }
    if (error.code.trim().isNotEmpty) {
      return error.code;
    }
  }
  return error.toString();
}
