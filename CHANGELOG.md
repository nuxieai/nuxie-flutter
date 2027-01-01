# Changelog

## [0.18.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.18.0` (bridge contract v5) and pin `nuxie-ios` `0.18.0` (`793ca4daec77`) and `nuxie-android` `0.18.0` (`b754d0be31d7`).
- Adopt the `nux` `0.20.0` embedded runtime (`nux-apple-v0.20.0` / `nux-android-v0.20.0`) and native SDK `0.18.0` updates across iOS and Android:
  - Android TalkBack semantic accessibility for engine-drawn Experiences and live-synthesized Luau audio (`Audio.start(...)`) via AAudio/AudioTrack.
  - Wave A `passiveStoreSync` coexistence & Adapty adapter support and Wave E sync migration directives & opt-in remote `billingAuthority`.
  - Embedded `nux` `0.20.0` improvements: direct-to-screen leading shaders, static leaf box filter & shader caches, Primer-native instance overrides, preview route jump, and native `appId` verification on identity-bound v1 manifests.

## [0.17.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.17.0` (bridge contract v5) and pin `nuxie-ios` `0.17.0` (`a1f1b651e87f`) and `nuxie-android` `0.17.0` (`691dc594c63e`).
- Adopt the `nux` `0.19.0` embedded runtime (`nux-apple-v0.19.0` / `nux-android-v0.19.0`) and native SDK `0.17.0` updates across iOS and Android:
  - **Breaking standalone bundle format change (`PRMP` v37 -> v44, wire v8 floor):** standalone `.nux` bundles built for `0.16.x` (`planFormat: 37`) or earlier pre-v44 formats are rejected by native manifest and binary-header validation. Rebuild standalone bundles with a `PRMP` v44-compatible `nux` compiler (`0.19.0+`), re-sign signed bundles, and increment the bundle `version` when anti-rollback protection is enabled.
  - Advances the embedded Primer / `nux` runtime with named slots & `has_slot`, `match` variant destructuring, resource `retry`, `append` list mutations, and anchored overlays & declarative focus.
  - Brings in native Wave 6B anchored overlay hit-test yielding and declarative focus/blur plumbing, native presentation settlement (`nux_machine_presentation_settled`), the iOS store ownership recovery fix, and Android custom-data SQLite resilience fixes.

## [0.16.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.16.0` (bridge contract v5) and pin `nuxie-ios` `0.16.0` (`2f59535ac2a6`) and `nuxie-android` `0.16.0` (`69c6ac7827a9`).
- Adopt the `nux` `0.18.0` embedded runtime (`nux-apple-v0.18.0` / `nux-android-v0.18.0`) and native SDK `0.16.0` updates across iOS and Android:
  - **Breaking standalone bundle format change (`PRMP` v36 -> v37, wire v7 floor):** standalone `.nux` bundles built for `0.15.x` (`planFormat: 36`) or earlier pre-v37 formats are rejected by native manifest and binary-header validation. Rebuild standalone bundles with a `PRMP` v37-compatible `nux` compiler (`0.18.0+`), re-sign signed bundles, and increment the bundle `version` when anti-rollback protection is enabled.
  - Brings in native `0.15.1` / `0.16.0` preview live-swap fixes (deferring `Show` push commands until post-change sync publishes the updated Draft catalog, keeping the open preview visible until replacement download completes, and serializing modal teardown before presenting the replacement).
  - Brings in native runtime support for SDK custom data (`sdk_public_read`, live `GET /v1/custom-data`) and in-memory signed customer identity proofs (`X-Nuxie-Identity-Proof`), alongside Scene3d/Luau audio routing and `NuxMachine` component artboard materialization and transition improvements.
- CI and build tooling improvements: reuse validated native SDK bundles across protected CI and release jobs on the same agent, use the Bazel repository cache for digest-pinned `rules_flutter`, and restrict Flutter SDK precaching to supported platform artifacts.

## [0.15.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.15.0`, advance bridge contract to v5, and pin `nuxie-ios` `0.15.0` (`e66aa593a13e`) and `nuxie-android` `0.15.0` (`e8edf8b787b6`).
- Add Host-App QR preview bridge (`PreviewSession`, `PreviewSessionState`, `NuxiePreviewMode`, `previewSession`, `previewSessionStream`, `startPreviewSession`, `resetPreviewSession`, `exitPreviewSession`) and unified deep-link routing (`handleDeepLink`, `handleIntent`, `NuxieDeepLinkResult`), with cold-start link buffering, preview transition fencing, and offline Production feature snapshot preservation/restoration on preview exit across iOS and Android.
- Bring in native `0.15.0` updates across iOS and Android while keeping the embedded runtime at `nux` `0.17.0` (`nux-apple-v0.17.0` / `nux-android-v0.17.0`, C-API ABI v5, strict `PRMP` v36):
  - **Breaking native channel-mode change:** retires `NuxieRuntimeMode.staging` and the `pk_draft` staging key namespace in favor of isolated host-app `PreviewSession` links (`ps:*`).
  - Hardens Android API 23–25 dialog navigation bar scrim handling and system-bar presentation coordination.

## [0.14.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.14.0` and pin `nuxie-ios` `0.14.0` (`12540acde662`) and `nuxie-android` `0.14.0` (`820f6f6f3c68`).
- Adopt the unified `nux` `0.17.0` embedded runtime across iOS (`nux-apple-v0.17.0`) and Android (`nux-android-v0.17.0`) (`a9f419961e97`) with C-API ABI v5, zero legacy `.riv` runtime code, and strict `PRMP` v36 standalone bundle enforcement.
  - **Breaking standalone bundle format change (`PRMP` v35 -> v36):** standalone `.nux` bundles built for `0.13.0` (`planFormat: 35`) or earlier pre-v36 formats are rejected by native manifest and binary-header validation. Rebuild standalone bundles with a `PRMP` v36-compatible `nux` compiler (`0.17.0+`), re-sign signed bundles, and increment the bundle `version` when anti-rollback protection is enabled.
- Bring in native `0.14.0` runtime upgrades across iOS and Android: Primer root `status-bar` and `home-bar` appearance wired into UIKit / Android `WindowInsetsControllerCompat`, plus `pk_draft` staging key support, W25 `PreviewSession` redemption, `show_experience` push delivery, and fail-closed `410` handling.

## [0.13.0]

- Bump `nuxie_flutter`, `nuxie_flutter_platform_interface`, `nuxie_flutter_native`, `nuxie_flutter_bloc`, and `nuxie_flutter_riverpod` to `0.13.0` and pin `nuxie-ios` `0.13.0` (`0617d83b8e8e`) and `nuxie-android` `0.13.0` (`da04c2d15ba0`).
- Adopt the unified `nux` `0.16.0` embedded runtime across iOS (`nux-apple-v0.16.0`) and Android (`nux-android-v0.16.0`) with strict `PRMP` v35 standalone bundle enforcement.
  - **Breaking standalone bundle format change (`PRMP` v30 -> v35):** standalone `.nux` bundles built for `0.12.0` (`planFormat: 30`) or earlier pre-v35 formats are rejected by native manifest and binary-header validation. Rebuild standalone bundles with a `PRMP` v35-compatible `nux` compiler (`0.16.0+`), re-sign signed bundles, and increment the bundle `version` when anti-rollback protection is enabled.
- Bring in native `0.13.0` runtime upgrades across iOS and Android: Core Haptics / Android `Vibrator` haptic playback, exhaustive system permissions and capability manifests, host-extensible auth/health/system adapters, and priority media scheduling / startup performance improvements.

## [0.12.0]

- Upgrade `NATIVE-PINS.json` to canonical schema v2 and pin `nuxie-ios` `0.12.0` (`d189993718`) and `nuxie-android` `0.12.0` (`7365977f6d`).
- Migrate iOS (`NuxStandaloneBridge.swift`) and Android (`NuxStandaloneBridge.kt`) standalone bridges to shared native `NuxStandaloneBridgeCore` / `NuxBridgeWire`.
- Replace legacy Web Breakout / `WebCheckoutRouting` with generic Web Surface Sessions (`WebReturnMode`, `WebSessionLifecycleStatus`, `WebSessionRequest`, `WebSession`, `WebSessionStatus`, `prepareWebSession`, `openWebSession`, `openWebSessionFromRequest`, `getWebSessionStatus`, `reconcilePendingWebSession`).
- Add CocoaPods `.podspec` (`packages/nuxie_flutter_native/ios/nuxie_flutter_native.podspec`) alongside SwiftPM.
- Add zero-dependency `RevenueCatPurchaseController` and `SuperwallPurchaseController` adapters, `NuxieScope`, `NuxieStatusBuilder`, `NuxieScope`-aware `NuxieFeatureBuilder`, `Nuxie.diagnose()` / `NuxieDiagnosticSnapshot`, `NuxView.onIntrinsicSizeChanged`, and `NuxViewController.intrinsicSize`.
- Add canonical standalone wire conformance tests against `nux-bridge-conformance.json`.

## [0.11.0]

- Reset pre-1.0 wrapper version to `0.11.0` and pin `nuxie-ios` `0.11.0` (`7366c7cac`) and `nuxie-android` `0.11.0` (`bc7cadb0c`).
- Cut over native runtime artifact verification and preparation to `Nux`, `NuxMachine`, and `NUX_RUNTIME_USE_LOCAL`.
- Align Flutter public API and Pigeon bridge with the 0.11.0 native Sync engine (`hasFeature`, `spendFeature`, `refreshFeatures`, `navigate`, `reset`, `experiencesEnabled`, updated `FeatureAccess` and `ExperienceRef`; remove legacy locale/activity/usage shims).

## 1.0.0

First public stable release of the Nuxie Flutter SDK for iOS and Android.
