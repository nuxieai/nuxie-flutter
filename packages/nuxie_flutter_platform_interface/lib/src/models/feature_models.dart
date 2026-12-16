import 'package:flutter/foundation.dart';

class FeatureAccess {
  const FeatureAccess({
    required this.featureId,
    required this.allowed,
    this.isMetered = false,
    this.unlimited = false,
    this.balance,
    this.endsAtMs,
    this.staleAtMs,
  });

  final String featureId;
  final bool allowed;
  final bool isMetered;
  final bool unlimited;
  final int? balance;
  final int? endsAtMs;
  final int? staleAtMs;

  bool get hasAccess => allowed;
  bool get hasBalance => unlimited || (balance ?? 0) > 0;
  DateTime? get endsAt => endsAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(endsAtMs!, isUtc: true);
  DateTime? get staleAt => staleAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(staleAtMs!, isUtc: true);

  bool canAfford([int requiredBalance = 1]) {
    if (!allowed) return false;
    if (!isMetered || unlimited) return true;
    return (balance ?? 0) >= (requiredBalance < 1 ? 1 : requiredBalance);
  }

  @override
  bool operator ==(Object other) =>
      other is FeatureAccess &&
      featureId == other.featureId &&
      allowed == other.allowed &&
      isMetered == other.isMetered &&
      unlimited == other.unlimited &&
      balance == other.balance &&
      endsAtMs == other.endsAtMs &&
      staleAtMs == other.staleAtMs;

  @override
  int get hashCode => Object.hash(
    featureId,
    allowed,
    isMetered,
    unlimited,
    balance,
    endsAtMs,
    staleAtMs,
  );
}

/// Authoritative server outcome for spending units of a metered feature.
class SpendResult {
  const SpendResult({
    required this.featureId,
    required this.operation,
    required this.amount,
    required this.spent,
    this.reason,
    required this.balance,
    required this.unlimited,
  });

  final String featureId;
  final String operation;
  final int amount;
  final bool spent;
  final String? reason;
  final int balance;
  final bool unlimited;

  @override
  bool operator ==(Object other) =>
      other is SpendResult &&
      featureId == other.featureId &&
      operation == other.operation &&
      amount == other.amount &&
      spent == other.spent &&
      reason == other.reason &&
      balance == other.balance &&
      unlimited == other.unlimited;

  @override
  int get hashCode => Object.hash(
    featureId,
    operation,
    amount,
    spent,
    reason,
    balance,
    unlimited,
  );
}

enum FeatureState { unknown, reconciling, ready }

/// One immutable native publication.
final class NuxieFeatureSnapshot {
  NuxieFeatureSnapshot({
    required this.state,
    required Map<String, FeatureAccess> all,
  }) : all = Map.unmodifiable(all);
  NuxieFeatureSnapshot.unknown() : state = FeatureState.unknown, all = const {};
  final FeatureState state;
  final Map<String, FeatureAccess> all;
  FeatureAccess? operator [](String featureId) => all[featureId];
  @override
  bool operator ==(Object other) =>
      other is NuxieFeatureSnapshot &&
      state == other.state &&
      mapEquals(all, other.all);
  @override
  int get hashCode => Object.hash(
    state,
    Object.hashAllUnordered(
      all.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// Private transport publication metadata, not a customer identity.
final class NativeFeatureSnapshot {
  const NativeFeatureSnapshot({
    required this.session,
    required this.identityGeneration,
    required this.revision,
    required this.value,
  });
  final String session;
  final int identityGeneration;
  final int revision;
  final NuxieFeatureSnapshot value;
}
