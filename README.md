# Nuxie for Flutter

Deliver native Experiences. Let your Flutter app react to what happens.

Nuxie helps people discover, activate, and subscribe in your app through remotely
published Experiences. The Flutter SDK connects directly to Nuxie's iOS and Android
SDKs: the native engines run Journeys, present Experiences, handle purchases, and
maintain Feature access. Dart gives you a small, typed interface and reactive state.

## Your first integration

Use Flutter 3.41+ / Dart 3.11+, iOS 15+, and Android API 23+. Install the SDK:

```sh
flutter pub add nuxie_flutter:^0.13.0
```

iOS supports Swift Package Manager (recommended) and ships a CocoaPods podspec alongside SwiftPM. Android resolves Nuxie's native SDK from Maven
Central. Follow [native setup](docs/native-setup.md) for your host. The Bloc and
Riverpod adapters are optional.

```dart
import 'package:flutter/widgets.dart';
import 'package:nuxie_flutter/nuxie_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final nuxie = Nuxie.instance;

  // Subscribe before configuration if you need early App Actions.
  nuxie.appActions.listen((action) {
    // Route authored actions into your app using action.name and action.payload.
  });

  await nuxie.configure(const NuxieConfiguration(
    apiKeys: NuxieApiKeys(
      ios: String.fromEnvironment('NUXIE_IOS_API_KEY'),
      android: String.fromEnvironment('NUXIE_ANDROID_API_KEY'),
    ),
  ));

  runApp(MyApp(nuxie: nuxie));
}
```

`MyApp` is your own app. Pass the client into your widgets or state container as
`NuxieClient`; your app's tests can provide a fake. The singleton is available before
configuration so callback listeners never have to race native startup.

The API keys are your **public app keys**, one per platform. Never put a workspace
secret or server credential in a mobile app. Only the current platform's key is used.

## Three concepts to learn

| Concept | What your app does | What Nuxie does |
| --- | --- | --- |
| Events | `trigger('library_opened')` | Captures the event and evaluates authored Journeys. |
| Features | Observe `features`, query `hasFeature`, or consume usage | Maintains access and reconciles purchase evidence with server authority. |
| App Actions | Listen to `appActions` | Delivers named actions authored inside an Experience. |

You do not fetch a profile, select an Experience version, manage an event queue,
or render a Nuxie view inside a Flutter widget.

## Trigger an Experience

```dart
await nuxie.trigger('premium_library_requested', properties: {
  'source': 'library_tab',
});
```

In Nuxie, author a Journey whose entry condition matches this event and publish it
for the app/environment. Native code decides whether and when to present its
Experience. The example app's Events tab lets you try any authored event.

The Future means the native method was invoked. It does **not** mean an Experience
was shown, access was granted, the event reached the server, or the Journey finished.
Global activity is useful for observation; it is not a per-trigger result.

```dart
await nuxie.dismiss();
```

Dismissal respects native in-flight purchase work and the Journey's authored dismissal
behavior. It is safe to call when no Experience is visible.

## Make access reactive

```dart
NuxieFeatureBuilder(
  client: nuxie,
  featureId: 'premium_library',
  builder: (context, access, state) {
    if (state == FeatureState.unknown) {
      return const CircularProgressIndicator();
    }
    return access?.allowed == true
        ? const LibraryContent()
        : const UpgradeButton();
  },
)
```

The widgets in the builder are your own UI. For more control, use
`ValueListenableBuilder<NuxieFeatureSnapshot>` with `nuxie.features`.

- **unknown:** access has not been admitted for the current customer.
- **reconciling:** native access includes a verified-purchase projection awaiting reconciliation.
- **ready:** the native snapshot is reconciled. It does not imply an active network connection.

The snapshot is immutable and globally scoped. Unknown is not an access denial, and
an empty ready snapshot is valid. Logout invalidates the old customer's state.

For a particular threshold or fresh server authority, query explicitly:

```dart
final access = await nuxie.hasFeature(
  'exports',
  requiredBalance: 1,
  refresh: true,
);
```

A remote failure is an error, not a synthesized denial.

## Spend metered Features

```dart
final result = await nuxie.spendFeature(
  'exports',
  amount: 1,
  operation: persistedActionId,
);
if (result.spent) {
  await exportDocument();
} else {
  showMessage(result.reason ?? 'Export is unavailable.');
}
```

`spent` means the server deducted the requested units (or an unlimited source covered the spend).
Spending the final unit still succeeds with `result.balance == 0`.
Persist a stable `operation` ID with your action and reuse it across retries for idempotency.

Your host action and the spend command are separate operations. Server-side work still
needs your backend's own authorization and idempotency.

## Purchases work natively by default

No purchase controller is needed for Nuxie's built-in StoreKit / Play Billing handling.
Native Journeys retain product selection, offer context, transaction verification,
finishing, recovery, and Feature reconciliation.

A settings-screen restore is one call:

```dart
final result = await nuxie.restorePurchases();
// Inspect result.type: restored, noPurchases, or failed.
```

Already have a billing provider? Configure it once:

```dart
final configuration = NuxieConfiguration(
  apiKeys: const NuxieApiKeys(ios: 'ios_public_key', android: 'android_public_key'),
  billing: NuxieBilling.external(MyPurchaseController()),
);

class MyPurchaseController implements NuxiePurchaseController {
  @override
  Future<PurchaseResult> purchase(NuxieStoreProduct product) async {
    // Resolve the exact product and offer in your provider, then map its outcome.
    // Return purchased only after that provider confirms success.
    return const PurchaseResult.cancelled();
  }

  @override
  Future<RestoreResult> restorePurchases() async {
    // Call your provider and map restored / noPurchases / failed accurately.
    return const RestoreResult.noPurchases();
  }
}
```

This controller is an integration skeleton, not a working provider implementation.
Keep store IDs and platform offer context intact. Reject purchase contexts your provider
cannot honor instead of silently selecting another offer. `purchased`, `cancelled`,
`pending`, and `failed(message)` are distinct outcomes. Request IDs and native callback
completion stay inside the SDK.

External success is the provider's declaration; it does not invent store evidence or
immediately grant Features. Native Feature state remains the access source of truth.
Advanced native integrations can select `NuxieBilling.native(handling:
PurchaseHandlingMode.observer)` when the host owns transaction finishing. This is
separate from external billing ownership.

## Identity and lifecycle

```dart
await nuxie.identify('customer_123', userProperties: {'plan': 'free'});
await nuxie.reset(); // Logout; clears cached Sync state and mints a fresh anonymous ID.
```

Configuration is immutable while running. Concurrent identical configuration calls
share setup; a different configuration fails rather than partially reconfiguring
billing. `shutdown()` is available for explicit teardown; normal applications let the
native SDK manage their lifecycle.

Cancel subscriptions when their owner is disposed. App Actions are a live,
non-replaying stream. Attach navigation handlers to a router that can accept or
queue an action before its navigator is mounted.

## Run the SDK Lab

The [example app](packages/nuxie_flutter/example) runs on both iOS and Android. It has
three screens, an automated validation action, and displays command results alongside real native callbacks:

- **Connect:** configure, inspect versions/identity, identify/reset, restore, shutdown.
- **Features:** observe readiness and balances, query cached/fresh access, spend metered units, refresh all features.
- **Events:** trigger published Experiences, route deep links with `navigate`, dismiss native presentation, inspect App Actions.

```sh
cd packages/nuxie_flutter/example
flutter pub get
flutter run -d <device-id> \
  --dart-define=NUXIE_IOS_API_KEY=<public-key> \
  --dart-define=NUXIE_ANDROID_API_KEY=<public-key> \
  --dart-define=NUXIE_EVENT=premium_library_requested \
  --dart-define=NUXIE_FEATURE=exports
```

The same published Experience, presented natively from the Lab on iOS and Android:

<p>
  <img src="docs/screenshots/ios-experience.png" width="220" alt="Published Experience running in the iOS Flutter example" />
  <img src="docs/screenshots/android-experience.png" width="220" alt="Published Experience running in the Android Flutter example" />
</p>

You can also enter public keys and event/Feature names in the app. The Lab selects the
development environment. That environment normally uses Nuxie's hosted development
ingest; an attended local-backend validation uses native test-host configuration,
not a production Dart endpoint override.

## More detail

[API reference](docs/api-reference.md) · [Native setup](docs/native-setup.md) ·
[Bloc and Riverpod](docs/adapters.md) · [Testing](docs/testing.md) ·
[Architecture](docs/architecture.md) · [Troubleshooting](docs/troubleshooting.md)

## Build pool

With the homelab client configured, the existing SDK build/test frontends and
readiness gate submit to the shared pool automatically. A full readiness request
is split into independently placed portable, Android and Apple phases.
Portable checks run once; phases that consume build products prepare those
products on their selected host. The ordinary full-check command retains all
checks, and each phase returns its outputs before the next starts. Portable work can use
Linux, WSL or macOS; Apple work selects a Mac, and engine checks require the
pinned installed editor. Missing tools cause a refusal before execution.
Running builds are not restarted when the client is updated.

Products return to the checkout's declared artifact paths. Logs, test diagnostics
and request timings are retained under `.nuxie/homelab/` and
`.nuxie/homelab-timings/`. A failed remote test remains a failure and does not
fall back to local compilation. See the [SDK pool operations guide](https://github.com/nuxieai/nuxie-dev/blob/main/docs/operations/sdk-bazel-build.md#shared-pool-execution-for-every-sdk).
