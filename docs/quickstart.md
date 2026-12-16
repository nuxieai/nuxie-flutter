# Quickstart

Start with the [README](../README.md#your-first-integration). It walks through configuration, events, reactive Features, usage, and billing.

For this source preview, first follow [native setup](native-setup.md). Use matching native sources; the old 0.1 artifacts do not implement this contract.

1. Create an iOS App Platform and an Android App Platform in Nuxie. Copy each public key.
2. Inject `NuxieClient` into your app. Subscribe to App Actions before calling `configure`.
3. Configure once with `NuxieConfiguration(apiKeys: NuxieApiKeys(...))`.
4. Publish an Experience for the same app/environment with an event trigger.
5. Call `trigger` with that event.
6. Render access from `features`; use `hasFeature(..., refresh: true)` or `refreshFeatures()` for fresh server authority and `spendFeature(...)` for metered usage.

The [SDK Lab](../packages/nuxie_flutter/example) lets you exercise this sequence without writing a host app first.
