# API reference

Import `package:nuxie_flutter/nuxie_flutter.dart`. Depend on `NuxieClient` in your application; use `Nuxie.instance` as its production implementation.

## Lifecycle and configuration

| Member | Contract |
| --- | --- |
| `configure(NuxieConfiguration)` | Configures the native SDK. Equivalent concurrent calls share setup. A different configuration fails until shutdown. |
| `isConfigured` | True only after setup and contract validation succeed. |
| `versions` | Wrapper version plus native version and bridge contract after setup. |
| `shutdown()` | Tears down the connection, settles pending native controller requests, and returns Features to unknown. Await before configuring again. |

Configuration contains platform public keys, environment (`production` by default), log level (`warning`), `experiencesEnabled` (`true` by default), `previewMode` (`NuxiePreviewMode.automatic` by default), `previewOverlayEnabled` (`true` by default), optional `previewUrlScheme`, and billing (`NuxieBilling.native()` by default). External billing accepts one `NuxiePurchaseController`. Observer handling is a native billing option.

## Customer identity

| Method | Parameters / behavior |
| --- | --- |
| `identify(distinctId)` | Optional JSON `userProperties` and `userPropertiesSetOnce`. |
| `reset()` | Clears identified customer state, wipes cached Sync state, and mints a fresh anonymous identity. |
| `getDistinctId()` / `getAnonymousId()` | Current native identity strings. |
| `getIsIdentified()` | Whether the native customer is identified. |

## Events, navigation, and App Actions

`trigger(event, properties: ...)` returns `Future<void>` after invoking native capture. It is not a presentation or access result. Event names must be nonempty and cannot start with `$`, which is reserved for internal events. Properties must be finite JSON values; cyclic objects are rejected.

`dismiss()` requests native Experience dismissal.

`navigate(url)` routes an incoming deep link or URL to the currently presented Nux Experience, returning `true` if handled.

`appActions` is a live broadcast `Stream<NuxieAppAction>`: name, optional payload, and `ExperienceRef` (`experienceId`, optional `experienceVersion`). It does not replay old actions. Own and cancel your subscriptions.

## Features

`features` is a stable `ValueListenable<NuxieFeatureSnapshot>`. Its immutable `all` map contains `FeatureAccess` values; `state` is `unknown`, `reconciling`, or `ready`. Each publication is a coherent native snapshot. Empty ready is meaningful. Missing access and unknown readiness must not become a fabricated denial.

`FeatureAccess` preserves `featureId`, `allowed` (`hasAccess`), `isMetered`, `unlimited`, nullable integer `balance`, nullable `endsAtMs` (`endsAt`), nullable `staleAtMs` (`staleAt`), `hasBalance`, and `canAfford([requiredBalance])`.

| Method | Defaults and result |
| --- | --- |
| `hasFeature(id, requiredBalance: 1, refresh: false)` | Returns `FeatureAccess` from cached Sync facts when fresh, or forces a `POST /v1/sync` refresh when `refresh: true`. |
| `spendFeature(id, amount: 1, operation)` | Atomically spends positive whole units via `POST /v1/spend` and returns `SpendResult` (`featureId`, `operation`, `amount`, `spent`, `reason`, `balance`, `unlimited`). Supply a stable `operation` ID for idempotent retries. |
| `refreshFeatures()` | Forces a fresh sync and returns all evaluated `FeatureAccess` snapshots keyed by feature ID. |

`NuxieFeatureBuilder(client:, featureId:, builder:)` rebuilds from the reactive snapshot. Its builder receives `(context, access, state)`. It does not fetch, spend, or reinterpret access.

## Commerce

`restorePurchases()` returns `RestoreResult` with `restored`, `noPurchases`, or `failed` type and optional failure message. It routes through the configured native or external billing owner.

An external controller implements `purchase(NuxieStoreProduct)` and `restorePurchases()`. Purchase outcomes are `PurchaseResult.purchased()`, `.cancelled()`, `.pending()`, or `.failed(message)`. Native request IDs are implementation details. Requests expire after 120 seconds; late completions cannot fulfill another request.

The product includes Nuxie and store identifiers, platform, optional base plan / purchase option / offer / Placement, available display name and price, Apple billing plan, and Apple introductory eligibility JWS. Available description, product type, period/count, and introductory terms are preserved; Android may omit terms that its public native model does not expose. Preserve the exact selected commercial context. If your provider cannot honor an eligibility override or billing plan, fail explicitly. Do not log eligibility tokens. Android display price can be absent; resolve the selected offer through your billing provider.

## Host-App QR Previews, Web Funnels & Web Surface Sessions

Connect incoming Universal Links, Android App Links, and custom-scheme preview links in one line using `app_links`:

```dart
AppLinks().uriLinkStream.listen(Nuxie.instance.handleDeepLink);
```

| Method / Stream | Behavior |
| --- | --- |
| `canHandlePreviewUrl(url)` | Returns `true` if `url` (`Uri` or `String`) carries a Nuxie Host-App preview bootstrap token (safe to call before `configure()`). |
| `canHandleWebClaimUrl(url, { claimQueryParameter })` | Returns `true` if `url` carries a Nuxie `/r/<token>` or query claim token (safe to call before `configure()`). |
| `handleDeepLink(url, { claimQueryParameter })` | Accepts a `Uri` or `String`, checks preview links first then web-claim links, and returns `NuxieDeepLinkResult?` (`PreviewDeepLinkResult` or `WebClaimDeepLinkResult`). |
| `handleIntent({ claimQueryParameter })` | Android helper that inspects and handles the current launch/resume Activity `Intent` for preview or web-claim links (returns `null` on iOS). |
| `startPreviewSession(token, { deviceName })` | Redeems a single-use preview bootstrap token (or full preview URL) manually and activates an isolated `ps:*` preview session. |
| `resetPreviewSession({ resetClock = true })` | Resets isolated preview state (`POST /v1/preview/reset`) and starts a fresh preview state generation. |
| `exitPreviewSession()` | Exits the active or fail-closed ended preview session, wiping isolated preview storage and restoring the configured channel. |
| `previewSession` / `previewSessionStream` | Reactive `ValueListenable<PreviewSessionState>` and broadcast `Stream<PreviewSessionState>` (`PreviewSessionInactive`, `PreviewSessionActive`, `PreviewSessionEnded`). |
| `redeemWebClaimUrl(url, { claimQueryParameter })` | Extracts and redeems a web claim token from `url`, throwing `WebFunnelException` (`invalid_url`) if absent. |
| `redeemWebClaimToken(token)` | Redeems a raw Web2App or Web Surface Session return claim token directly. |
| `prepareWebSession(WebSessionRequest)` | Pre-stages a `WebSession` (`sessionId`, `sessionUrl`, `expiresAtMs`, optional `precreatedStripeSessionId`). |
| `openWebSession(WebSession)` | Opens a prepared `WebSession` in the external browser and arms foreground status reconciliation. |
| `openWebSessionFromRequest(WebSessionRequest)` | Opens a Web Surface Session for a `WebSessionRequest` (reusing a matching pre-staged session or preparing a fresh one). |
| `getWebSessionStatus(sessionId)` | Queries server-side lifecycle status (`WebSessionStatus`) for a Web Surface Session. |
| `reconcilePendingWebSession()` | Reconciles any pending App-to-Web surface session on demand. |
| `webClaimRedemptions` | Live broadcast `Stream<WebClaimRedemptionResult>` emitted when a claim is redeemed. |
| `webClaimFailures` | Live broadcast `Stream<WebFunnelException>` emitted when claim redemption fails (covers direct and background reconciliation failures on iOS, and direct claim calls on Android). |

## Errors

Commands throw `NuxieException` (or `WebFunnelException` for structured Web2App / Web Surface Session failures with optional `statusCode`, `manageUrl`, `retryAfterMs`, and `isRetryable`) for invalid configuration, unavailable lifecycle, unsupported platforms, incompatible native bridge versions, and native failures. Invalid Dart arguments throw `ArgumentError`. A thrown transport error is not proof that a spend was cancelled; retry with the same `operation` ID. Restore and purchase business outcomes use their typed results.
