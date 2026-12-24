import 'package:meta/meta.dart';

import 'web_funnel_models.dart';

/// Target channel kind of a redeemed Host-App `PreviewSession`.
enum PreviewTargetKind {
  draft('draft'),
  production('production');

  const PreviewTargetKind(this.wireValue);
  final String wireValue;

  static PreviewTargetKind? fromWireValue(String? value) => switch (value) {
    'draft' => PreviewTargetKind.draft,
    'production' => PreviewTargetKind.production,
    _ => null,
  };
}

/// Pinning policy for a `PreviewSession` target (Draft build or Production release).
enum PreviewPinMode {
  pinned('pinned'),
  followHead('follow_head');

  const PreviewPinMode(this.wireValue);
  final String wireValue;

  static PreviewPinMode? fromWireValue(String? value) => switch (value) {
    'pinned' => PreviewPinMode.pinned,
    'follow_head' => PreviewPinMode.followHead,
    _ => null,
  };
}

/// Active metadata for a redeemed Host-App `PreviewSession` (`ps:*`).
@immutable
final class PreviewSession {
  const PreviewSession({
    required this.sessionId,
    required this.targetKind,
    this.draftId,
    this.draftName,
    this.draftSlug,
    this.targetReleaseId,
    required this.pinMode,
    this.buildId,
    required this.stateGeneration,
    required this.clockOffsetSecs,
    required this.expiresAtMs,
    this.initialExperienceId,
    this.lastPushedExperienceId,
    required this.pushSeq,
    this.deviceName,
    required this.namespace,
  });

  final String sessionId;
  final PreviewTargetKind targetKind;
  final String? draftId;
  final String? draftName;
  final String? draftSlug;
  final String? targetReleaseId;
  final PreviewPinMode pinMode;
  final String? buildId;
  final int stateGeneration;
  final int clockOffsetSecs;
  final int expiresAtMs;
  final String? initialExperienceId;
  final String? lastPushedExperienceId;
  final int pushSeq;
  final String? deviceName;
  final String namespace;

  bool get isDraftPreview => targetKind == PreviewTargetKind.draft;
  bool get isProductionPreview => targetKind == PreviewTargetKind.production;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PreviewSession &&
          sessionId == other.sessionId &&
          targetKind == other.targetKind &&
          draftId == other.draftId &&
          draftName == other.draftName &&
          draftSlug == other.draftSlug &&
          targetReleaseId == other.targetReleaseId &&
          pinMode == other.pinMode &&
          buildId == other.buildId &&
          stateGeneration == other.stateGeneration &&
          clockOffsetSecs == other.clockOffsetSecs &&
          expiresAtMs == other.expiresAtMs &&
          initialExperienceId == other.initialExperienceId &&
          lastPushedExperienceId == other.lastPushedExperienceId &&
          pushSeq == other.pushSeq &&
          deviceName == other.deviceName &&
          namespace == other.namespace;

  @override
  int get hashCode => Object.hash(
    sessionId,
    targetKind,
    draftId,
    draftName,
    draftSlug,
    targetReleaseId,
    pinMode,
    buildId,
    stateGeneration,
    clockOffsetSecs,
    expiresAtMs,
    initialExperienceId,
    lastPushedExperienceId,
    pushSeq,
    deviceName,
    namespace,
  );
}

/// Fail-closed lifecycle state of the SDK's Host-App `PreviewSession`.
@immutable
sealed class PreviewSessionState {
  const PreviewSessionState();

  const factory PreviewSessionState.inactive() = PreviewSessionInactive;
  const factory PreviewSessionState.active(PreviewSession session) =
      PreviewSessionActive;
  const factory PreviewSessionState.ended({
    PreviewSession? session,
    required String reason,
    required String message,
  }) = PreviewSessionEnded;

  bool get isActive => this is PreviewSessionActive;
  bool get isEnded => this is PreviewSessionEnded;
  bool get isPreviewMode => this is! PreviewSessionInactive;

  PreviewSession? get session => switch (this) {
    PreviewSessionInactive() => null,
    PreviewSessionActive(:final session) => session,
    PreviewSessionEnded(:final session) => session,
  };
}

final class PreviewSessionInactive extends PreviewSessionState {
  const PreviewSessionInactive();

  @override
  bool operator ==(Object other) => other is PreviewSessionInactive;

  @override
  int get hashCode => (PreviewSessionInactive).hashCode;
}

final class PreviewSessionActive extends PreviewSessionState {
  const PreviewSessionActive(this.session);

  @override
  final PreviewSession session;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PreviewSessionActive && session == other.session;

  @override
  int get hashCode => Object.hash(PreviewSessionActive, session);
}

final class PreviewSessionEnded extends PreviewSessionState {
  const PreviewSessionEnded({
    this.session,
    required this.reason,
    required this.message,
  });

  @override
  final PreviewSession? session;
  final String reason;
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PreviewSessionEnded &&
          session == other.session &&
          reason == other.reason &&
          message == other.message;

  @override
  int get hashCode => Object.hash(PreviewSessionEnded, session, reason, message);
}

/// Session-fenced native preview session state event delivered from the platform bridge.
@immutable
final class NativePreviewSessionState {
  const NativePreviewSessionState({
    required this.session,
    required this.value,
  });

  final String session;
  final PreviewSessionState value;
}

/// Outcome of routing an incoming URL or Android `Intent` through `handleDeepLink` / `handleIntent`.
@immutable
sealed class NuxieDeepLinkResult {
  const NuxieDeepLinkResult();

  const factory NuxieDeepLinkResult.preview(PreviewSession session) =
      PreviewDeepLinkResult;
  const factory NuxieDeepLinkResult.webClaim(WebClaimRedemptionResult webClaim) =
      WebClaimDeepLinkResult;
}

final class PreviewDeepLinkResult extends NuxieDeepLinkResult {
  const PreviewDeepLinkResult(this.session);

  final PreviewSession session;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PreviewDeepLinkResult && session == other.session;

  @override
  int get hashCode => Object.hash(PreviewDeepLinkResult, session);
}

final class WebClaimDeepLinkResult extends NuxieDeepLinkResult {
  const WebClaimDeepLinkResult(this.webClaim);

  final WebClaimRedemptionResult webClaim;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WebClaimDeepLinkResult && webClaim == other.webClaim;

  @override
  int get hashCode => Object.hash(WebClaimDeepLinkResult, webClaim);
}
