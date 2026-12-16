# Changelog

## [0.11.0]

- Reset pre-1.0 wrapper version to `0.11.0` and pin `nuxie-ios` `0.11.0` (`7366c7cac`) and `nuxie-android` `0.11.0` (`bc7cadb0c`).
- Cut over native runtime artifact verification and preparation to `Nux`, `NuxMachine`, and `NUX_RUNTIME_USE_LOCAL`.
- Align Flutter public API and Pigeon bridge with the 0.11.0 native Sync engine (`hasFeature`, `spendFeature`, `refreshFeatures`, `navigate`, `reset`, `experiencesEnabled`, updated `FeatureAccess` and `ExperienceRef`; remove legacy locale/activity/usage shims).

## 1.0.0

First public stable release of the Nuxie Flutter SDK for iOS and Android.
