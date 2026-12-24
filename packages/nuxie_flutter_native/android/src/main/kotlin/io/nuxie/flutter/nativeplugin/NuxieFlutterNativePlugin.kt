package io.nuxie.flutter.nativeplugin

import ai.nuxie.sdk.AppAction
import ai.nuxie.sdk.AppActionValue
import ai.nuxie.sdk.LogLevel
import ai.nuxie.sdk.Nuxie
import ai.nuxie.sdk.NuxieConfiguration
import ai.nuxie.sdk.NuxieDeepLinkResult
import ai.nuxie.sdk.NuxieEnvironment
import ai.nuxie.sdk.NuxieListener
import ai.nuxie.sdk.NuxiePreviewMode
import ai.nuxie.sdk.billing.NuxiePurchaseDelegate
import ai.nuxie.sdk.billing.PurchaseHandlingMode
import ai.nuxie.sdk.billing.PurchaseResult
import ai.nuxie.sdk.billing.RestoreResult
import ai.nuxie.sdk.billing.StoreProduct
import ai.nuxie.sdk.features.FeatureAccess
import ai.nuxie.sdk.features.FeatureInfo
import ai.nuxie.sdk.features.SpendResult
import ai.nuxie.sdk.preview.PreviewSession
import ai.nuxie.sdk.preview.PreviewSessionException
import ai.nuxie.sdk.preview.PreviewSessionState
import ai.nuxie.sdk.webfunnel.WebClaimContext
import ai.nuxie.sdk.webfunnel.WebClaimFeatureAccess
import ai.nuxie.sdk.webfunnel.WebClaimRedemptionResult
import ai.nuxie.sdk.webfunnel.WebFunnelException
import ai.nuxie.sdk.webfunnel.WebSession
import ai.nuxie.sdk.webfunnel.WebSessionRequest
import ai.nuxie.sdk.webfunnel.WebSessionStatus
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject

class NuxieFlutterNativePlugin : FlutterPlugin, ActivityAware, PluginRegistry.NewIntentListener, PNuxieHostApi {
  private var activity: Activity? = null
  private var activityBinding: ActivityPluginBinding? = null
  private var latestIntent: Intent? = null
  private var currentSession: String? = null
  private var identityEpoch: Long = 0L
  private var lastRequestedDistinctId: String? = null
  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activity = binding.activity
    activityBinding = binding
    latestIntent = binding.activity.intent
    binding.addOnNewIntentListener(this)
    standaloneBridge?.updateHostActivity(binding.activity)
  }
  override fun onDetachedFromActivity() {
    activityBinding?.removeOnNewIntentListener(this)
    activityBinding = null
    activity = null
    latestIntent = null
    standaloneBridge?.updateHostActivity(null)
  }
  override fun onDetachedFromActivityForConfigChanges() {
    activityBinding?.removeOnNewIntentListener(this)
    activityBinding = null
    activity = null
    standaloneBridge?.updateHostActivity(null)
  }
  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    activity = binding.activity
    activityBinding = binding
    latestIntent = latestIntent ?: binding.activity.intent
    binding.addOnNewIntentListener(this)
    standaloneBridge?.updateHostActivity(binding.activity)
  }
  override fun onNewIntent(intent: Intent): Boolean {
    latestIntent = intent
    return false
  }
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
  private lateinit var applicationContext: Context
  private var flutterApi: PNuxieFlutterApi? = null
  private val cachedWebSessions = LinkedHashMap<String, WebSession>()
  private var standaloneBridge: FlutterNuxStandaloneBridge? = null
  private val purchaseBridge = FlutterPurchaseDelegateBridge(
    emit = { request ->
      scope.launch {
        when (request) {
          is FlutterCommerceRequest.Purchase ->
            flutterApi?.onPurchaseRequest(request.value) { }
          is FlutterCommerceRequest.Restore ->
            flutterApi?.onRestoreRequest(request.value) { }
        }
      }
    },
  )
  private val sdkListener = object : NuxieListener {
    override fun onAppActionRequested(sdk: Nuxie, action: AppAction) {
      scope.launch {
        if (owner !== this@NuxieFlutterNativePlugin) return@launch
        flutterApi?.onAppAction(action.toPigeon()) { }
      }
    }
    override fun onWebClaimRedeemed(sdk: Nuxie, result: WebClaimRedemptionResult) {
      scope.launch {
        if (owner !== this@NuxieFlutterNativePlugin) return@launch
        val attached = currentSession ?: return@launch
        flutterApi?.onWebClaimRedeemed(
          PWebClaimRedemptionEvent(
            session = attached,
            identityGeneration = Nuxie.features.snapshot.value.identityGeneration,
            result = result.toPigeon(),
          ),
        ) { }
      }
    }
  }

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    applicationContext = binding.applicationContext
    flutterApi = PNuxieFlutterApi(binding.binaryMessenger)
    standaloneBridge = FlutterNuxStandaloneBridge(
      applicationContext = applicationContext,
      scope = scope,
      activityProvider = { activity },
      flutterApiProvider = { flutterApi },
      assetPathLookup = { assetKey, packageName ->
        if (packageName.isNullOrEmpty()) {
          binding.flutterAssets.getAssetFilePathByName(assetKey)
        } else {
          binding.flutterAssets.getAssetFilePathByName(assetKey, packageName)
        }
      },
    )
    binding.platformViewRegistry.registerViewFactory(
      "io.nuxie.flutter/nux_view",
      FlutterNuxPlatformViewFactory { standaloneBridge },
    )
    PNuxieHostApi.setUp(binding.binaryMessenger, this)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    PNuxieHostApi.setUp(binding.binaryMessenger, null)
    purchaseBridge.cancelPending("module_destroyed")
    standaloneBridge?.cancelAll("module_destroyed")
    standaloneBridge = null
    if (Nuxie.listener === sdkListener) {
      Nuxie.listener = null
    }
    if (owner === this) { owner = null }
    currentSession = null
    identityEpoch++
    lastRequestedDistinctId = null
    latestIntent = null
    cachedWebSessions.clear()
    snapshotJob?.cancel()
    previewJob?.cancel()
    flutterApi = null
    scope.cancel()
  }

  private var snapshotJob: Job? = null
  private var previewJob: Job? = null
  companion object {
    private var owner: NuxieFlutterNativePlugin? = null
    private var configurationKey: List<Any?>? = null
    /** Native debug-host seam; never a Dart configuration option. */
    var configureDevelopmentHost: ((NuxieConfiguration) -> Unit)? = null
  }

  override fun configure(request: PConfigureRequest, callback: (Result<PVersions>) -> Unit) {
    runCatching {
      val apiKey = requireNotNull(request.apiKey).also { require(it.isNotBlank()) }
      val session = requireNotNull(request.session)
      if (owner != null && owner !== this) {
        throw FlutterError("engineAlreadyAttached", "Nuxie is owned by another engine", null)
      }
      val key = listOf(
        apiKey,
        request.environment,
        request.logLevel,
        request.experiencesEnabled ?: true,
        request.purchaseHandlingMode,
        request.usingPurchaseController,
        request.previewMode ?: "automatic",
        request.previewOverlayEnabled ?: true,
        request.previewUrlScheme,
      )
      if (configurationKey != null && configurationKey != key) {
        throw FlutterError("alreadyConfigured", "Shutdown before changing configuration", null)
      }
      if (Nuxie.isSetup && configurationKey == null) {
        throw FlutterError("alreadyConfigured", "Native SDK was configured outside this bridge", null)
      }
      owner = this
      currentSession = session
      identityEpoch++
      lastRequestedDistinctId = null
      purchaseBridge.cancelPending("session_replaced")
      snapshotJob?.cancel()
      previewJob?.cancel()
      cachedWebSessions.clear()
      Nuxie.listener = sdkListener
      val config = configuration(apiKey, request)
      if ((applicationContext.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
        configureDevelopmentHost?.invoke(config)
      }
      if (Nuxie.isSetup) {
        Nuxie.setPurchaseDelegate(config.purchaseDelegate)
      } else {
        Nuxie.setup(activity ?: applicationContext, config)
      }
      configurationKey = key
      fun emitFeatureSnapshot(value: FeatureInfo.Snapshot) {
        if (currentSession != session) return
        if (Nuxie.previewSessionState.value is PreviewSessionState.Ended) return
        flutterApi?.onFeatureSnapshot(
          PFeatureSnapshot(
            session = session,
            identityGeneration = value.identityGeneration,
            revision = value.revision,
            state = when (value.state) {
              FeatureInfo.State.Unknown -> "unknown"
              FeatureInfo.State.Ready -> "ready"
              FeatureInfo.State.Reconciling -> "reconciling"
            },
            all = value.all.entries.associate { (k, v) -> k as String? to v.toPigeon() as PFeatureAccess? },
          ),
        ) { }
      }
      var lastRuntimeKey: String? = null
      var lastEmittedPreviewState: PreviewSessionState? = null
      fun emitPreviewIfChanged(value: PreviewSessionState, replaySnapshotOnTransition: Boolean) {
        if (currentSession != session) return
        if (lastEmittedPreviewState == value) return
        val nextRuntimeKey = value.runtimeTransitionKey()
        val runtimeChanged = lastRuntimeKey != null && lastRuntimeKey != nextRuntimeKey
        if (runtimeChanged) {
          cachedWebSessions.clear()
          identityEpoch++
          lastRequestedDistinctId = null
        }
        lastRuntimeKey = nextRuntimeKey
        lastEmittedPreviewState = value
        flutterApi?.onPreviewSessionState(
          PPreviewSessionStateEvent(
            session = session,
            state = value.toPigeon(),
          ),
        ) { }
        if (runtimeChanged && replaySnapshotOnTransition && value !is PreviewSessionState.Ended) {
          emitFeatureSnapshot(Nuxie.features.snapshot.value)
        }
      }
      previewJob = scope.launch {
        Nuxie.previewSessionState.collect { value ->
          emitPreviewIfChanged(value, replaySnapshotOnTransition = true)
        }
      }
      snapshotJob = scope.launch {
        Nuxie.features.snapshot.collect { value ->
          if (currentSession != session) return@collect
          val currentPreview = Nuxie.previewSessionState.value
          emitPreviewIfChanged(currentPreview, replaySnapshotOnTransition = false)
          if (currentPreview is PreviewSessionState.Ended) {
            return@collect
          }
          emitFeatureSnapshot(value)
        }
      }
      PVersions(Nuxie.version, 5)
    }.onFailure {
      if (owner === this && !Nuxie.isSetup) {
        owner = null
        currentSession = null
        if (Nuxie.listener === sdkListener) Nuxie.listener = null
        snapshotJob?.cancel()
        previewJob?.cancel()
        purchaseBridge.cancelPending("setup_failed")
      }
    }.let(callback)
  }

  override fun restorePurchases(callback: (Result<PRestoreResult>) -> Unit) {
    scope.launch {
      runCatching {
        when (Nuxie.restorePurchases()) {
          RestoreResult.Restored -> PRestoreResult(type = "restored")
          RestoreResult.NoPurchases -> PRestoreResult(type = "no_purchases")
          is RestoreResult.Failed -> PRestoreResult(type = "failed", message = "restoreFailed")
        }
      }.let(callback)
    }
  }

  override fun shutdown(callback: (Result<Unit>) -> Unit) {
    snapshotJob?.cancel()
    previewJob?.cancel()
    configurationKey = null
    owner = null
    currentSession = null
    identityEpoch++
    lastRequestedDistinctId = null
    cachedWebSessions.clear()
    purchaseBridge.cancelPending("sdk_shutdown")
    scope.launch {
      runCatching {
        Nuxie.shutdownAndAwait()
        if (Nuxie.listener === sdkListener) {
          Nuxie.listener = null
        }
      }.onSuccess {
        callback(Result.success(Unit))
      }.onFailure { error ->
        callback(Result.failure(error))
      }
    }
  }

  override fun identify(
    distinctId: String,
    userProperties: Map<String?, Any?>?,
    userPropertiesSetOnce: Map<String?, Any?>?,
    callback: (Result<Unit>) -> Unit,
  ) {
    runCatching {
      val trimmedId = distinctId.trim()
      require(trimmedId.isNotEmpty()) { "distinctId must not be blank." }
      val changingIdentity = if (lastRequestedDistinctId != null) {
        lastRequestedDistinctId != trimmedId
      } else {
        !Nuxie.isIdentified || Nuxie.distinctId != trimmedId
      }
      if (changingIdentity) {
        identityEpoch++
        cachedWebSessions.clear()
      }
      lastRequestedDistinctId = trimmedId
      Nuxie.identify(
        distinctId = distinctId,
        userProperties = userProperties.stringKeyed(),
        userPropertiesSetOnce = userPropertiesSetOnce.stringKeyed(),
      )
    }.onSuccess {
      callback(Result.success(Unit))
    }.onFailure { callback(Result.failure(it)) }
  }

  override fun reset(callback: (Result<Unit>) -> Unit) {
    scope.launch {
      identityEpoch++
      lastRequestedDistinctId = null
      cachedWebSessions.clear()
      runCatching { Nuxie.reset() }
        .onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(it)) }
    }
  }

  override fun getDistinctId(callback: (Result<String>) -> Unit) {
    callback(Result.success(Nuxie.distinctId))
  }

  override fun getAnonymousId(callback: (Result<String>) -> Unit) {
    callback(Result.success(Nuxie.anonymousId))
  }

  override fun getIsIdentified(callback: (Result<Boolean>) -> Unit) {
    callback(Result.success(Nuxie.isIdentified))
  }

  override fun trigger(event: String, properties: Map<String?, Any?>?) {
    Nuxie.trigger(event, properties.stringKeyed())
  }

  override fun dismiss(callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching { Nuxie.dismiss() }
        .onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(it)) }
    }
  }

  override fun navigate(url: String, callback: (Result<Boolean>) -> Unit) {
    runCatching { Nuxie.navigate(url) }.let(callback)
  }

  override fun canHandleWebClaimUrl(
    url: String,
    claimQueryParameter: String?,
    callback: (Result<Boolean>) -> Unit,
  ) {
    runCatching { Nuxie.canHandleWebClaimUrl(url, claimQueryParameter) }.let(callback)
  }

  override fun canHandlePreviewUrl(
    url: String,
    callback: (Result<Boolean>) -> Unit,
  ) {
    runCatching { Nuxie.canHandlePreviewUrl(url) }.let(callback)
  }

  override fun handleDeepLink(
    url: String,
    claimQueryParameter: String?,
    callback: (Result<PDeepLinkResult?>) -> Unit,
  ) {
    val session = currentSession
    val epoch = identityEpoch
    scope.launch {
      runCatching { Nuxie.handleDeepLink(url, claimQueryParameter)?.toPigeon() }
        .onSuccess { callback(Result.success(it)) }
        .onFailure {
          emitWebClaimFailureIfCurrent(session, epoch, it)
          callback(Result.failure(mapNativeError(it)))
        }
    }
  }

  override fun handleIntent(
    claimQueryParameter: String?,
    callback: (Result<PDeepLinkResult?>) -> Unit,
  ) {
    val session = currentSession
    val epoch = identityEpoch
    scope.launch {
      runCatching {
        val liveActivity = requireLiveActivity()
        Nuxie.handleIntent(latestIntent ?: liveActivity.intent, claimQueryParameter)?.toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure {
          emitWebClaimFailureIfCurrent(session, epoch, it)
          callback(Result.failure(mapNativeError(it)))
        }
    }
  }

  override fun startPreviewSession(
    token: String,
    deviceName: String?,
    callback: (Result<PPreviewSession>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        Nuxie.startPreviewSession(
          bootstrapToken = token,
          deviceName = deviceName?.trim()?.takeIf { it.isNotEmpty() },
        ).toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun resetPreviewSession(
    resetClock: Boolean,
    callback: (Result<PPreviewSession>) -> Unit,
  ) {
    scope.launch {
      runCatching { Nuxie.resetPreviewSession(resetClock = resetClock).toPigeon() }
        .onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun exitPreviewSession(callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching {
        Nuxie.exitPreviewSession()
        Unit
      }.onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun redeemWebClaimUrl(
    url: String,
    claimQueryParameter: String?,
    callback: (Result<PWebClaimRedemptionResult>) -> Unit,
  ) {
    val session = currentSession
    val epoch = identityEpoch
    scope.launch {
      if (!Nuxie.canHandleWebClaimUrl(url, claimQueryParameter)) {
        callback(
          Result.failure(
            mapNativeError(
              WebFunnelException(
                code = "invalid_url",
                message = "URL does not carry a valid web claim token.",
                isRetryable = false,
              ),
            ),
          ),
        )
        return@launch
      }
      runCatching {
        Nuxie.redeemWebClaim(Uri.parse(url), claimQueryParameter)?.toPigeon()
          ?: throw WebFunnelException(
            code = "invalid_url",
            message = "URL does not carry a valid web claim token.",
            isRetryable = false,
          )
      }.onSuccess { callback(Result.success(it)) }
        .onFailure {
          emitWebClaimFailureIfCurrent(session, epoch, it)
          callback(Result.failure(mapNativeError(it)))
        }
    }
  }

  override fun redeemWebClaimToken(
    token: String,
    callback: (Result<PWebClaimRedemptionResult>) -> Unit,
  ) {
    val session = currentSession
    val epoch = identityEpoch
    scope.launch {
      runCatching { Nuxie.redeemWebClaim(token).toPigeon() }
        .onSuccess { callback(Result.success(it)) }
        .onFailure {
          emitWebClaimFailureIfCurrent(session, epoch, it)
          callback(Result.failure(mapNativeError(it)))
        }
    }
  }

  override fun prepareWebSession(
    request: PWebSessionRequest,
    callback: (Result<PWebSession>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        val prepared = Nuxie.prepareWebSession(request.toNative())
        cacheWebSession(prepared)
        prepared.toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun openWebSession(
    session: PWebSession,
    callback: (Result<Unit>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        val liveActivity = requireLiveActivity()
        Nuxie.openWebSession(liveActivity, resolveWebSession(session))
      }.onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun openWebSessionFromRequest(
    request: PWebSessionRequest,
    callback: (Result<PWebSession>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        val liveActivity = requireLiveActivity()
        val opened = Nuxie.openWebSession(liveActivity, request.toNative())
        cacheWebSession(opened)
        opened.toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun getWebSessionStatus(
    sessionId: String,
    callback: (Result<PWebSessionStatus>) -> Unit,
  ) {
    scope.launch {
      runCatching { Nuxie.getWebSessionStatus(sessionId).toPigeon() }
        .onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  override fun reconcilePendingWebSession(
    callback: (Result<Unit>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        Nuxie.reconcilePendingWebSession()
        Unit
      }.onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(mapNativeError(it))) }
    }
  }

  private fun emitWebClaimFailureIfCurrent(
    session: String?,
    expectedEpoch: Long,
    error: Throwable,
  ) {
    val webError = error as? WebFunnelException ?: return
    if (owner !== this || session == null || currentSession != session) return
    if (identityEpoch != expectedEpoch) return
    val liveGeneration = Nuxie.features.snapshot.value.identityGeneration
    flutterApi?.onWebClaimFailed(
      PWebClaimFailureEvent(
        session = session,
        identityGeneration = liveGeneration,
        code = webError.code,
        message = webError.message,
        statusCode = webError.statusCode?.toLong(),
        manageUrl = webError.manageUrl,
        retryAfterMs = webError.retryAfterMillis,
        isRetryable = webError.isRetryable,
      ),
    ) { }
  }

  private fun requireLiveActivity(): Activity {
    val current = activity
    if (current == null || current.isFinishing || current.isDestroyed) {
      throw FlutterError("missingActivity", "A foreground Activity is required for this Web Funnel operation", null)
    }
    return current
  }

  private fun cacheWebSession(session: WebSession) {
    cachedWebSessions.remove(session.sessionId)
    cachedWebSessions[session.sessionId] = session
    while (cachedWebSessions.size > 64) {
      val oldest = cachedWebSessions.keys.firstOrNull() ?: break
      cachedWebSessions.remove(oldest)
    }
  }

  private fun resolveWebSession(session: PWebSession): WebSession {
    val sessionId = session.sessionId?.takeIf { it.isNotBlank() }
      ?: throw FlutterError("invalidArgument", "Missing sessionId", null)
    val sessionUrl = session.sessionUrl?.takeIf { it.isNotBlank() }
      ?: throw FlutterError("invalidArgument", "Missing sessionUrl", null)
    val expiresAtMs = session.expiresAtMs
      ?: throw FlutterError("invalidArgument", "Missing expiresAtMs", null)
    val cached = cachedWebSessions[sessionId]
    if (
      cached != null &&
      cached.sessionUrl == sessionUrl &&
      cached.expiresAtMillis == expiresAtMs &&
      cached.precreatedStripeSessionId == session.precreatedStripeSessionId
    ) {
      return cached
    }
    throw WebFunnelException(
      code = "web_session_identity_mismatch",
      message = "Web session is no longer active or belongs to a different account; prepare a fresh session.",
      isRetryable = false,
    )
  }

  override fun hasFeature(
    featureId: String,
    requiredBalance: Long,
    refresh: Boolean,
    callback: (Result<PFeatureAccess>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        Nuxie.hasFeature(
          featureId = featureId,
          requiredBalance = requiredBalance.toInt(),
          refresh = refresh,
        ).toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(it)) }
    }
  }

  override fun spendFeature(
    featureId: String,
    amount: Long,
    operation: String?,
    callback: (Result<PSpendResult>) -> Unit,
  ) {
    scope.launch {
      runCatching {
        Nuxie.spendFeature(
          featureId = featureId,
          amount = amount.toInt(),
          operationId = operation,
        ).toPigeon()
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(it)) }
    }
  }

  override fun refreshFeatures(callback: (Result<Map<String?, PFeatureAccess?>>) -> Unit) {
    scope.launch {
      runCatching {
        Nuxie.refreshFeatures().entries.associate { (k, v) ->
          k as String? to v.toPigeon() as PFeatureAccess?
        }
      }.onSuccess { callback(Result.success(it)) }
        .onFailure { callback(Result.failure(it)) }
    }
  }

  override fun completePurchase(requestId: String, result: PPurchaseResult) {
    purchaseBridge.completePurchase(requestId, result)
  }

  override fun completeRestore(requestId: String, result: PRestoreResult) {
    purchaseBridge.completeRestore(requestId, result)
  }

  override fun nuxPreload(sourceJson: String, callback: (Result<Unit>) -> Unit) {
    val bridge = standaloneBridge
    if (bridge == null) {
      callback(Result.failure(FlutterError("nativeUnavailable", "Flutter engine detached.", null)))
      return
    }
    bridge.preload(sourceJson, callback)
  }

  override fun nuxPresent(startPayloadJson: String, callback: (Result<Unit>) -> Unit) {
    val bridge = standaloneBridge
    if (bridge == null) {
      callback(Result.failure(FlutterError("nativeUnavailable", "Flutter engine detached.", null)))
      return
    }
    bridge.present(startPayloadJson, callback)
  }

  override fun nuxUpdateResources(sessionId: String, resourcesJson: String) {
    standaloneBridge?.updateResources(sessionId, resourcesJson)
  }

  override fun nuxSetColorScheme(sessionId: String, colorScheme: String) {
    standaloneBridge?.setColorScheme(sessionId, colorScheme)
  }

  override fun nuxUpdateHandlers(
    sessionId: String,
    sendKeys: List<PNuxExternKey?>,
    sourceKeys: List<PNuxExternKey?>,
    useDefaultAppAdapter: Boolean,
    storeMode: String,
  ) {
    standaloneBridge?.updateHandlers(
      sessionId = sessionId,
      sendKeys = sendKeys,
      sourceKeys = sourceKeys,
      useDefaultAppAdapter = useDefaultAppAdapter,
      storeMode = storeMode,
    )
  }

  override fun nuxDismiss(
    sessionId: String,
    reason: String?,
    callback: (Result<Unit>) -> Unit,
  ) {
    val bridge = standaloneBridge
    if (bridge == null) {
      callback(Result.success(Unit))
      return
    }
    bridge.dismiss(sessionId, reason, callback)
  }

  override fun nuxHandleBackPress(
    sessionId: String,
    callback: (Result<Boolean>) -> Unit,
  ) {
    val bridge = standaloneBridge
    if (bridge == null) {
      callback(Result.success(false))
      return
    }
    bridge.handleBackPress(sessionId, callback)
  }

  override fun nuxDisposeView(sessionId: String) {
    standaloneBridge?.disposeView(sessionId)
  }

  override fun completeNuxExternCall(requestId: String, result: PNuxExternResult) {
    standaloneBridge?.completeExternCall(requestId, result)
  }

  override fun completeNuxStoreProduct(
    requestId: String,
    response: PNuxStoreProductResponse,
  ) {
    standaloneBridge?.completeStoreProduct(requestId, response)
  }

  override fun completeNuxStoreHas(requestId: String, response: PNuxStoreHasResponse) {
    standaloneBridge?.completeStoreHas(requestId, response)
  }

  override fun completeNuxStoreStatus(requestId: String, status: String) {
    standaloneBridge?.completeStoreStatus(requestId, status)
  }

  private fun configuration(
    apiKey: String,
    request: PConfigureRequest,
  ): NuxieConfiguration = NuxieConfiguration(apiKey).apply {
    environment = if (request.environment == "development") {
      NuxieEnvironment.DEVELOPMENT
    } else {
      NuxieEnvironment.PRODUCTION
    }
    logLevel = when (request.logLevel) {
      "verbose" -> LogLevel.VERBOSE
      "debug" -> LogLevel.DEBUG
      "info" -> LogLevel.INFO
      "error" -> LogLevel.ERROR
      "none" -> LogLevel.NONE
      else -> LogLevel.WARN
    }
    experiencesEnabled = request.experiencesEnabled ?: true
    previewMode = when (request.previewMode) {
      "enabled" -> NuxiePreviewMode.ENABLED
      "disabled" -> NuxiePreviewMode.DISABLED
      else -> NuxiePreviewMode.AUTOMATIC
    }
    previewOverlayEnabled = request.previewOverlayEnabled ?: true
    request.previewUrlScheme?.trim()?.takeIf { it.isNotEmpty() }?.let {
      previewUrlScheme = it
    }
    purchaseHandlingMode = if (request.purchaseHandlingMode == "observer") {
      PurchaseHandlingMode.APP_MANAGED
    } else {
      PurchaseHandlingMode.NUXIE_MANAGED
    }
    if (request.usingPurchaseController == true) {
      purchaseDelegate = purchaseBridge
    }
  }
}

private fun Map<String?, Any?>?.stringKeyed(): Map<String, Any?>? =
  this?.entries?.mapNotNull { (key, value) -> key?.let { it to value } }?.toMap()

private fun FeatureAccess.toPigeon(): PFeatureAccess = PFeatureAccess(
  featureId = featureId,
  allowed = allowed,
  isMetered = isMetered,
  unlimited = unlimited,
  balance = balance?.toLong(),
  endsAtMs = endsAtMillis,
  staleAtMs = staleAtMillis,
)

private fun SpendResult.toPigeon(): PSpendResult = PSpendResult(
  featureId = featureId,
  operation = operation,
  amount = amount.toLong(),
  spent = spent,
  reason = reason,
  balance = balance.toLong(),
  unlimited = unlimited,
)

private fun AppAction.toPigeon(): PAppAction = PAppAction(
  name = name,
  payload = payload?.mapValues { (_, value) -> value.bridgeValue },
  experience = PExperienceRef(
    experienceId = experience.experienceId,
    experienceVersion = experience.experienceVersion,
  ),
)

private fun mapNativeError(error: Throwable): Throwable {
  if (error is WebFunnelException) {
    val details = mutableMapOf<String, Any?>(
      "isWebFunnelError" to true,
      "code" to error.code,
      "message" to error.message,
      "isRetryable" to error.isRetryable,
    )
    error.statusCode?.let { details["statusCode"] = it }
    error.manageUrl?.let { details["manageUrl"] = it }
    error.retryAfterMillis?.let { details["retryAfterMs"] = it }
    return FlutterError(error.code, error.message, details)
  }
  if (error is PreviewSessionException) {
    val code = when (error) {
      is PreviewSessionException.PreviewDisabledInBuild -> "previewDisabledInBuild"
      is PreviewSessionException.UserCancelled -> "previewUserCancelled"
      is PreviewSessionException.OverrideDisabled -> "previewOverrideDisabled"
      is PreviewSessionException.DraftBuildRequired -> "draftBuildRequired"
      is PreviewSessionException.Ended -> "previewSessionEnded"
      is PreviewSessionException.InvalidBootstrapToken -> "invalidBootstrapToken"
      is PreviewSessionException.NotActive -> "previewSessionNotActive"
      is PreviewSessionException.NetworkError -> "networkError"
    }
    return FlutterError(code, error.message, null)
  }
  return error
}

private fun PreviewSession.toPigeon(): PPreviewSession = PPreviewSession(
  sessionId = sessionId,
  targetKind = if (isDraftPreview) "draft" else "production",
  draftId = draftId,
  draftName = draftName,
  draftSlug = draftSlug,
  targetReleaseId = targetReleaseId,
  pinMode = pinMode.wireValue,
  buildId = buildId,
  stateGeneration = stateGeneration.toLong(),
  clockOffsetSecs = clockOffsetSecs,
  expiresAtMs = expiresAtMillis,
  initialExperienceId = initialExperienceId,
  lastPushedExperienceId = lastPushedExperienceId,
  pushSeq = pushSeq.toLong(),
  deviceName = deviceName,
  namespace = namespace,
)

private fun PreviewSessionState.runtimeTransitionKey(): String = when (this) {
  is PreviewSessionState.Inactive -> "inactive"
  is PreviewSessionState.Active -> "active:${session.sessionId}:${session.stateGeneration}"
  is PreviewSessionState.Ended -> "ended:${rawReason?.takeIf { it.isNotBlank() } ?: reason.wireValue}"
}

private fun PreviewSessionState.toPigeon(): PPreviewSessionState = when (this) {
  is PreviewSessionState.Inactive -> PPreviewSessionState(status = "inactive")
  is PreviewSessionState.Active -> PPreviewSessionState(
    status = "active",
    session = session.toPigeon(),
  )
  is PreviewSessionState.Ended -> PPreviewSessionState(
    status = "ended",
    session = session?.toPigeon(),
    reason = rawReason?.takeIf { it.isNotBlank() } ?: reason.wireValue,
    message = reason.humanSummary,
  )
}

private fun NuxieDeepLinkResult.toPigeon(): PDeepLinkResult = when (this) {
  is NuxieDeepLinkResult.Preview -> PDeepLinkResult(
    kind = "preview",
    previewSession = session.toPigeon(),
  )
  is NuxieDeepLinkResult.WebClaim -> PDeepLinkResult(
    kind = "webClaim",
    webClaim = result.toPigeon(),
  )
}

private const val MAX_WEB_JSON_DEPTH = 64

private fun encodeJsonValue(value: Any?, depth: Int = 0): Any {
  if (depth > MAX_WEB_JSON_DEPTH) {
    throw FlutterError("invalidArgument", "JSON value exceeds maximum nesting depth of $MAX_WEB_JSON_DEPTH", null)
  }
  return when (value) {
    null -> JSONObject.NULL
    is Map<*, *> -> JSONObject().apply {
      value.forEach { (k, v) ->
        if (k != null) {
          put(k.toString(), encodeJsonValue(v, depth + 1))
        }
      }
    }
    is Iterable<*> -> JSONArray().apply {
      value.forEach { put(encodeJsonValue(it, depth + 1)) }
    }
    is Array<*> -> JSONArray().apply {
      value.forEach { put(encodeJsonValue(it, depth + 1)) }
    }
    is Double -> if (value.isFinite()) value else JSONObject.NULL
    is Float -> if (value.isFinite()) value.toDouble() else JSONObject.NULL
    else -> value
  }
}

private fun encodeJsonObject(map: Map<String, Any?>?): String? {
  if (map == null) return null
  return (encodeJsonValue(map, 0) as JSONObject).toString()
}

private fun decodeJsonValue(value: Any?, depth: Int = 0): Any? {
  if (depth > MAX_WEB_JSON_DEPTH) {
    throw FlutterError("invalidArgument", "persistedStateJson exceeds maximum nesting depth of $MAX_WEB_JSON_DEPTH", null)
  }
  return when (value) {
    null, JSONObject.NULL -> null
    is JSONObject -> {
      val out = LinkedHashMap<String, Any?>()
      val keys = value.keys()
      while (keys.hasNext()) {
        val key = keys.next()
        out[key] = decodeJsonValue(value.opt(key), depth + 1)
      }
      out
    }
    is JSONArray -> List(value.length()) { index -> decodeJsonValue(value.opt(index), depth + 1) }
    else -> value
  }
}

private fun decodeJsonObject(raw: String?): Map<String, Any?>? {
  if (raw.isNullOrEmpty()) return null
  return try {
    val obj = JSONObject(raw)
    @Suppress("UNCHECKED_CAST")
    decodeJsonValue(obj, 0) as Map<String, Any?>
  } catch (error: FlutterError) {
    throw error
  } catch (error: Throwable) {
    throw FlutterError(
      "invalidArgument",
      "persistedStateJson must be a valid JSON object: ${error.message}",
      null,
    )
  }
}

private fun PWebSessionRequest.toNative(): WebSessionRequest {
  val params = targetParams?.entries
    ?.mapNotNull { (k, v) -> if (k != null && v != null) k to v else null }
    ?.toMap()
    ?.takeIf { it.isNotEmpty() }
  return WebSessionRequest(
    authoredExperienceId = authoredExperienceId,
    experienceId = experienceId,
    experienceVersionId = experienceVersionId,
    targetRoute = targetRoute,
    targetParams = params,
    targetQuery = targetQuery,
    persistedState = decodeJsonObject(persistedStateJson),
    productId = productId,
    locale = locale,
    customerEmail = customerEmail,
  )
}

private fun WebClaimFeatureAccess.toPigeon(): PWebClaimFeatureAccess = PWebClaimFeatureAccess(
  active = active,
  unlimited = unlimited,
  balance = balance?.toLong(),
  endsAtMs = endsAtMillis,
)

private fun WebClaimContext.toPigeon(): PWebClaimContext = PWebClaimContext(
  experienceId = experienceId,
  productId = productId,
  returnScreen = returnScreen,
  quizAnswers = quizAnswers.entries.associate { (k, v) -> k as String? to v.bridgeValue as Any? },
  attribution = attribution.entries.associate { (k, v) -> k as String? to v as String? },
  values = values.entries.associate { (k, v) -> k as String? to v.bridgeValue as Any? },
)

private fun WebClaimRedemptionResult.toPigeon(): PWebClaimRedemptionResult = PWebClaimRedemptionResult(
  status = status,
  outcome = outcome,
  kind = kind,
  personId = personId,
  verifiedEmail = verifiedEmail,
  stripeCustomerId = stripeCustomerId,
  entitlements = entitlements.entries.associate { (k, v) -> k as String? to v as Boolean? },
  features = features.entries.associate { (k, v) -> k as String? to v.toPigeon() as PWebClaimFeatureAccess? },
  customerPropertiesJson = if (customerProperties.isEmpty()) null else encodeJsonObject(customerProperties),
  webContext = webContext?.toPigeon(),
  authoredExperienceId = authoredExperienceId,
  returnRoute = returnRoute,
  returnParams = returnParams?.entries?.associate { (k, v) -> k as String? to v as String? },
  returnMode = returnMode?.wireValue,
  persistedStateJson = encodeJsonObject(persistedState),
  sessionId = sessionId,
  cancelled = cancelled,
)

private fun WebSession.toPigeon(): PWebSession = PWebSession(
  sessionId = sessionId,
  sessionUrl = sessionUrl,
  expiresAtMs = expiresAtMillis,
  precreatedStripeSessionId = precreatedStripeSessionId,
)

private fun WebSessionStatus.toPigeon(): PWebSessionStatus = PWebSessionStatus(
  sessionId = sessionId,
  status = status.wireValue,
  authoredExperienceId = authoredExperienceId,
  targetRoute = targetRoute,
  returnRoute = returnRoute,
  returnParams = returnParams?.entries?.associate { (k, v) -> k as String? to v as String? },
  returnMode = returnMode?.wireValue,
  persistedStateJson = encodeJsonObject(persistedState),
  claimToken = claimToken,
  completedAtMs = completedAtMillis,
  expiresAtMs = expiresAtMillis,
)

private val AppActionValue.bridgeValue: Any
  get() = when (this) {
    is AppActionValue.String -> value
    is AppActionValue.Int -> value
    is AppActionValue.Double -> value
    is AppActionValue.Bool -> value
  }

private sealed interface FlutterCommerceRequest {
  data class Purchase(val value: PPurchaseRequest) : FlutterCommerceRequest
  data class Restore(val value: PRestoreRequest) : FlutterCommerceRequest
}

private class FlutterPurchaseDelegateBridge(
  private val emit: (FlutterCommerceRequest) -> Unit,
  private val timeoutMs: Long = 120_000,
) : NuxiePurchaseDelegate {
  private val purchases = ConcurrentHashMap<String, CompletableDeferred<PurchaseResult>>()
  private val restores = ConcurrentHashMap<String, CompletableDeferred<RestoreResult>>()

  override suspend fun purchase(product: StoreProduct): PurchaseResult {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<PurchaseResult>()
    purchases[requestId] = deferred
    emit(
      FlutterCommerceRequest.Purchase(
        PPurchaseRequest(
          requestId = requestId,
          platform = "android",
          productId = product.productId,
          storeProductId = product.storeProductId,
          basePlanId = product.basePlanId,
          purchaseOptionId = product.purchaseOptionId,
          offerId = product.offerId,
          placementId = product.placementId,
          displayName = product.rawProduct?.name,
          description = product.rawProduct?.description,
          productType = product.rawProduct?.productType,
          displayPrice = null,
          timestampMs = System.currentTimeMillis(),
        ),
      ),
    )
    return try {
      withTimeoutOrNull(timeoutMs) { deferred.await() }
        ?: PurchaseResult.Failed(error("purchase_timeout"))
    } finally {
      purchases.remove(requestId)
    }
  }

  override suspend fun restorePurchases(): RestoreResult {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<RestoreResult>()
    restores[requestId] = deferred
    emit(
      FlutterCommerceRequest.Restore(
        PRestoreRequest(
          requestId = requestId,
          platform = "android",
          timestampMs = System.currentTimeMillis(),
        ),
      ),
    )
    return try {
      withTimeoutOrNull(timeoutMs) { deferred.await() }
        ?: RestoreResult.Failed(error("restore_timeout"))
    } finally {
      restores.remove(requestId)
    }
  }

  fun completePurchase(requestId: String, result: PPurchaseResult) {
    purchases.remove(requestId)?.complete(
      when (result.type?.lowercase()) {
        "purchased" -> PurchaseResult.Purchased
        "cancelled" -> PurchaseResult.Cancelled
        "pending" -> PurchaseResult.Pending
        else -> PurchaseResult.Failed(error(result.message ?: "purchase_failed"))
      },
    )
  }

  fun completeRestore(requestId: String, result: PRestoreResult) {
    restores.remove(requestId)?.complete(
      when (result.type?.lowercase()) {
        "restored" -> RestoreResult.Restored
        "no_purchases" -> RestoreResult.NoPurchases
        else -> RestoreResult.Failed(error(result.message ?: "restore_failed"))
      },
    )
  }

  fun cancelPending(reason: String) {
    purchases.values.forEach { it.complete(PurchaseResult.Failed(error(reason))) }
    restores.values.forEach { it.complete(RestoreResult.Failed(error(reason))) }
    purchases.clear()
    restores.clear()
  }

  private fun error(message: String): Throwable = IllegalStateException(message)
}
