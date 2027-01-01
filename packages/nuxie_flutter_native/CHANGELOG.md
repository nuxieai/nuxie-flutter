# Changelog

## [0.18.0]

- Bump to `0.18.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.18.0`, and pin `nuxie-ios` `0.18.0` (`793ca4daec77`) and `nuxie-android` `0.18.0` (`b754d0be31d7`), advancing the embedded runtime to `nux` `0.20.0` (`nux-apple-v0.20.0` / `nux-android-v0.20.0`).
- Adopt native `0.18.0` updates across iOS and Android: Android TalkBack semantic accessibility, Android live-synthesized Luau audio (`Audio.start(...)`) via AAudio/AudioTrack, Wave A `passiveStoreSync` coexistence & Wave E sync migration directives, and `nux` `0.20.0` rendering and Primer improvements.

## [0.17.0]

- Bump to `0.17.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.17.0`, and pin `nuxie-ios` `0.17.0` (`a1f1b651e87f`) and `nuxie-android` `0.17.0` (`691dc594c63e`), advancing the embedded runtime to `nux` `0.19.0` (`nux-apple-v0.19.0` / `nux-android-v0.19.0`, strict `PRMP` v44 / wire v8 standalone bundle floor).
- Adopt native `0.17.0` runtime updates across iOS and Android: named slots & `has_slot`, `match` variant destructuring, resource `retry`, `append` list mutations, anchored overlays & declarative focus (including Wave 6B hit-test yielding and focus/blur plumbing), native presentation settlement (`nux_machine_presentation_settled`), the iOS store ownership recovery fix, and Android custom-data SQLite resilience fixes.

## [0.16.0]

- Bump to `0.16.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.16.0`, and pin `nuxie-ios` `0.16.0` (`2f59535ac2a6`) and `nuxie-android` `0.16.0` (`69c6ac7827a9`), advancing the embedded runtime to `nux` `0.18.0` (`nux-apple-v0.18.0` / `nux-android-v0.18.0`, strict `PRMP` v37 / wire v7 standalone bundle floor).
- Adopt native `0.15.1` / `0.16.0` runtime updates across iOS and Android: preview `Show` sync-ordering and live-swap teardown fixes, SDK custom data and signed customer identity proof runtime support, Scene3d/Luau audio routing, and `NuxMachine` component artboard and transition improvements.

## [0.15.0]

- Bump to `0.15.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.15.0`, and pin `nuxie-ios` `0.15.0` (`e66aa593a13e`) and `nuxie-android` `0.15.0` (`e8edf8b787b6`), keeping `nux` `0.17.0` (`nux-apple-v0.17.0` / `nux-android-v0.17.0`, C-API ABI v5, strict `PRMP` v36).
- Add Pigeon/Swift/Kotlin Host-App QR preview bridge and unified deep-link routing (bridge contract v5), preview transition fencing, and offline Production feature snapshot preservation/restoration on preview exit across iOS and Android.
- Adopt native `0.15.0` updates retiring `NuxieRuntimeMode.staging` / `pk_draft` and adding Android API 23–25 dialog navigation bar scrim handling.

## [0.14.0]

- Bump to `0.14.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.14.0`, and pin `nuxie-ios` `0.14.0` (`12540acde662`) and `nuxie-android` `0.14.0` (`820f6f6f3c68`).
- Adopt `nux` `0.17.0` native runtimes (`nux-apple-v0.17.0` / `nux-android-v0.17.0`, C-API ABI v5, zero `.riv`) with strict `PRMP` v36 standalone bundle enforcement, Primer root `status-bar` / `home-bar` appearance, and `pk_draft` / W25 `PreviewSession` support.

## [0.13.0]

- Bump to `0.13.0`, align dependency constraint with `nuxie_flutter_platform_interface` `^0.13.0`, and pin `nuxie-ios` `0.13.0` (`0617d83b8e8e`) and `nuxie-android` `0.13.0` (`da04c2d15ba0`).
- Adopt `nux` `0.16.0` native runtimes with strict `PRMP` v35 standalone bundle enforcement, haptic playback, exhaustive permissions/capability manifests, and host-extensible adapters.

## [0.12.0]

- Bump to `0.12.0` and pin `nuxie-ios` `0.12.0` (`d189993718`) and `nuxie-android` `0.12.0` (`7365977f6d`).
- Migrate iOS and Android standalone bridges to shared native `NuxStandaloneBridgeCore` / `NuxBridgeWire`.
- Migrate Web Funnel Pigeon/Swift/Kotlin bridges from Web Breakout to generic Web Surface Sessions.
- Add `ios/nuxie_flutter_native.podspec` alongside SwiftPM and wire `PNuxIntrinsicSizeEvent` / `onNuxIntrinsicSize`.

## [0.11.0]

- Reset version to `0.11.0`, update native SDK pins (`nuxie-ios` 0.11.0 / `nuxie-android` 0.11.0), and align Pigeon/Swift/Kotlin bridges with the Sync APIs.

## 1.0.0

First public stable release.
