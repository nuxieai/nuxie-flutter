# Changelog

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
