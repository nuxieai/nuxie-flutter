package io.nuxie.flutter.nativeplugin

import ai.nuxie.sdk.AppAction
import ai.nuxie.sdk.AppActionValue
import ai.nuxie.sdk.LogLevel
import ai.nuxie.sdk.Nuxie
import ai.nuxie.sdk.NuxieConfiguration
import ai.nuxie.sdk.NuxieEnvironment
import ai.nuxie.sdk.NuxieListener
import ai.nuxie.sdk.billing.NuxiePurchaseDelegate
import ai.nuxie.sdk.billing.PurchaseHandlingMode
import ai.nuxie.sdk.billing.PurchaseResult
import ai.nuxie.sdk.billing.RestoreResult
import ai.nuxie.sdk.billing.StoreProduct
import ai.nuxie.sdk.features.FeatureAccess
import ai.nuxie.sdk.features.FeatureInfo
import ai.nuxie.sdk.features.SpendResult
import android.app.Activity
import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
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

class NuxieFlutterNativePlugin : FlutterPlugin, ActivityAware, PNuxieHostApi {
  private var activity: Activity? = null
  override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
  override fun onDetachedFromActivity() { activity = null }
  override fun onDetachedFromActivityForConfigChanges() { activity = null }
  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
  private lateinit var applicationContext: Context
  private var flutterApi: PNuxieFlutterApi? = null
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
      scope.launch { flutterApi?.onAppAction(action.toPigeon()) { } }
    }
  }

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    applicationContext = binding.applicationContext
    flutterApi = PNuxieFlutterApi(binding.binaryMessenger)
    PNuxieHostApi.setUp(binding.binaryMessenger, this)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    PNuxieHostApi.setUp(binding.binaryMessenger, null)
    purchaseBridge.cancelPending("module_destroyed")
    if (Nuxie.listener === sdkListener) {
      Nuxie.listener = null
    }
    if (owner === this) { owner = null }
    snapshotJob?.cancel()
    flutterApi = null
    scope.cancel()
  }

  private var snapshotJob: Job? = null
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
      )
      if (configurationKey != null && configurationKey != key) {
        throw FlutterError("alreadyConfigured", "Shutdown before changing configuration", null)
      }
      if (Nuxie.isSetup && configurationKey == null) {
        throw FlutterError("alreadyConfigured", "Native SDK was configured outside this bridge", null)
      }
      owner = this
      purchaseBridge.cancelPending("session_replaced")
      snapshotJob?.cancel()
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
      snapshotJob = scope.launch {
        Nuxie.features.snapshot.collect { value ->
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
      }
      PVersions(Nuxie.version, 2)
    }.onFailure {
      if (owner === this && !Nuxie.isSetup) {
        owner = null
        if (Nuxie.listener === sdkListener) Nuxie.listener = null
        snapshotJob?.cancel()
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
    configurationKey = null
    owner = null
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
