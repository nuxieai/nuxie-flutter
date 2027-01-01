# Changelog

## [0.18.0]

- Bump to `0.18.0` alongside `nuxie_flutter_platform_interface` `^0.18.0` and `nuxie_flutter_native` `^0.18.0`, targeting `nuxie-ios` `0.18.0` and `nuxie-android` `0.18.0` (`nux` `0.20.0`).
- Inherit native `0.18.0` runtime updates including Android TalkBack semantic accessibility, Android live-synthesized Luau audio (`Audio.start(...)`), Wave A `passiveStoreSync` coexistence & Wave E sync migration directives, and `nux` `0.20.0` rendering and Primer improvements.

## [0.17.0]

- Bump to `0.17.0` alongside `nuxie_flutter_platform_interface` `^0.17.0` and `nuxie_flutter_native` `^0.17.0`, targeting `nuxie-ios` `0.17.0` and `nuxie-android` `0.17.0` (`nux` `0.19.0`, strict `PRMP` v44 / wire v8 standalone bundle floor).
- Inherit native `0.17.0` runtime updates including named slots & `has_slot`, `match` variant destructuring, resource `retry`, `append` list mutations, anchored overlays & declarative focus (with Wave 6B hit-test yielding and focus/blur plumbing), native presentation settlement (`nux_machine_presentation_settled`), the iOS store ownership recovery fix, and Android custom-data SQLite resilience fixes.

## [0.16.0]

- Bump to `0.16.0` alongside `nuxie_flutter_platform_interface` `^0.16.0` and `nuxie_flutter_native` `^0.16.0`, targeting `nuxie-ios` `0.16.0` and `nuxie-android` `0.16.0` (`nux` `0.18.0`, strict `PRMP` v37 / wire v7 standalone bundle floor).
- Inherit native `0.16.0` runtime updates including preview live-swap fixes, custom data and signed customer identity proof runtime support, and CI/build improvements.

## [0.15.0]

- Bump to `0.15.0` alongside `nuxie_flutter_platform_interface` `^0.15.0` and `nuxie_flutter_native` `^0.15.0`, targeting `nuxie-ios` `0.15.0` and `nuxie-android` `0.15.0` (`nux` `0.17.0`, C-API ABI v5, strict `PRMP` v36 standalone bundle format).
- Add Host-App QR preview APIs (`previewSession`, `previewSessionStream`, `startPreviewSession`, `resetPreviewSession`, `exitPreviewSession`, `NuxiePreviewMode`) and unified deep-link handling (`handleDeepLink`, `handleIntent`, `NuxieDeepLinkResult`), with cold-start link buffering, preview transition fencing, and bridge contract v5.

## [0.14.0]

- Bump to `0.14.0` alongside `nuxie_flutter_platform_interface` `^0.14.0` and `nuxie_flutter_native` `^0.14.0`, targeting `nuxie-ios` `0.14.0` and `nuxie-android` `0.14.0` (`nux` `0.17.0`, C-API ABI v5, zero `.riv`, strict `PRMP` v36 standalone bundle format).

## [0.13.0]

- Bump to `0.13.0` alongside `nuxie_flutter_platform_interface` `^0.13.0` and `nuxie_flutter_native` `^0.13.0`, targeting `nuxie-ios` `0.13.0` and `nuxie-android` `0.13.0` (`nux` `0.16.0`, strict `PRMP` v35 standalone bundle format).

## [0.12.0]

- Bump to `0.12.0` alongside `nuxie_flutter_platform_interface` `^0.12.0` and `nuxie_flutter_native` `^0.12.0`.
- Add zero-dependency `RevenueCatPurchaseController` and `SuperwallPurchaseController` adapters.
- Add `NuxieScope`, `NuxieStatusBuilder`, `NuxieScope`-aware `NuxieFeatureBuilder`, `NuxieStatus`, `NuxieDiagnosticSnapshot`, and `Nuxie.diagnose()`.
- Add `NuxView.onIntrinsicSizeChanged` and `NuxViewController.intrinsicSize` backed by native intrinsic size events.

## [0.11.0]

- Reset version to `0.11.0` and align `NuxieClient` and `Nuxie` with the 0.11.0 native Sync SDK APIs.

## 1.0.0

First public stable release.
