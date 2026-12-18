# Changelog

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
