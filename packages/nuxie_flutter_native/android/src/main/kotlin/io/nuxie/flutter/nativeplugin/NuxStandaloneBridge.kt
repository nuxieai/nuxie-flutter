package io.nuxie.flutter.nativeplugin

import ai.nuxie.nux.NuxExternKey
import ai.nuxie.nux.NuxExternResult
import ai.nuxie.nux.NuxFailureCode
import ai.nuxie.nux.NuxOutcome
import ai.nuxie.nux.NuxStoreOffer
import ai.nuxie.nux.NuxStoreOfferKind
import ai.nuxie.nux.NuxStoreProduct
import ai.nuxie.nux.NuxValue
import ai.nuxie.nux.bridge.NuxBridgeEvent
import ai.nuxie.nux.bridge.NuxBridgeWire
import ai.nuxie.nux.bridge.NuxStandaloneBridgeCore
import android.app.Activity
import android.content.Context
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray

/**
 * Thin Pigeon and [PlatformView] adapter delegating standalone Nux lifecycle,
 * wire decoding, and async extern/store correlation to [NuxStandaloneBridgeCore].
 */
internal class FlutterNuxStandaloneBridge(
  private val applicationContext: Context,
  private val scope: CoroutineScope,
  private val activityProvider: () -> Activity?,
  private val flutterApiProvider: () -> PNuxieFlutterApi?,
  private val assetPathLookup: (assetKey: String, packageName: String?) -> String,
) {
  private val core = NuxStandaloneBridgeCore(
    contextProvider = { applicationContext },
    activityProvider = activityProvider,
    eventSink = ::dispatchEvent,
    assetPathResolver = assetPathLookup,
  )

  fun preload(sourceJson: String, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching { core.preload(sourceJson) }
        .onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(toFlutterError(it))) }
    }
  }

  fun present(startPayloadJson: String, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching { core.present(startPayloadJson) }
        .onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(toFlutterError(it))) }
    }
  }

  fun createPlatformView(context: Context, arguments: Any?): PlatformView {
    val payloadJson = arguments as? String ?: return EmptyPlatformView(context)
    val container = FrameLayout(context)
    return try {
      val sessionId = core.mountInlineView(payloadJson = payloadJson, container = container)
      FlutterNuxPlatformView(
        sessionId = sessionId,
        rootView = container,
        onDispose = ::disposeView,
      )
    } catch (error: Throwable) {
      val sessionId = NuxBridgeWire.extractSessionId(payloadJson)
      if (sessionId != null) {
        val (code, message) = NuxBridgeWire.errorCodeAndMessage(error)
        scope.launch {
          flutterApiProvider()?.onNuxOutcome(
            PNuxOutcomeEvent(
              sessionId = sessionId,
              kind = "failed",
              reason = null,
              errorCode = code,
              errorMessage = message,
            ),
          ) { }
        }
      }
      EmptyPlatformView(context)
    }
  }

  fun updateHostActivity(newActivity: Activity?) {
    core.updateHostActivity(newActivity)
  }

  fun handleBackPress(sessionId: String, callback: (Result<Boolean>) -> Unit) {
    scope.launch {
      callback(Result.success(core.handleBackPress(sessionId)))
    }
  }

  fun updateResources(sessionId: String, resourcesJson: String) {
    try {
      core.updateResources(sessionId, resourcesJson)
    } catch (error: Throwable) {
      throw toFlutterError(error)
    }
  }

  fun setColorScheme(sessionId: String, colorScheme: String) {
    try {
      core.setColorScheme(sessionId, colorScheme)
    } catch (error: Throwable) {
      throw toFlutterError(error)
    }
  }

  fun updateHandlers(
    sessionId: String,
    sendKeys: List<PNuxExternKey?>,
    sourceKeys: List<PNuxExternKey?>,
    useDefaultAppAdapter: Boolean,
    storeMode: String,
  ) {
    try {
      core.updateHandlers(
        sessionId = sessionId,
        calls = sendKeys.mapNotNull(::parsePigeonExternKey),
        reads = sourceKeys.mapNotNull(::parsePigeonExternKey),
        useDefaultAppAdapter = useDefaultAppAdapter,
        storeMode = storeMode,
      )
    } catch (error: Throwable) {
      throw toFlutterError(error)
    }
  }

  fun dismiss(sessionId: String, reason: String?, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching { core.dismiss(sessionId, reason) }
        .onSuccess { callback(Result.success(Unit)) }
        .onFailure { callback(Result.failure(toFlutterError(it))) }
    }
  }

  fun disposeView(sessionId: String) {
    core.disposeView(sessionId)
  }

  fun completeExternCall(requestId: String, result: PNuxExternResult) {
    core.completeExternCall(requestId, parseExternResult(result))
  }

  fun completeStoreProduct(requestId: String, response: PNuxStoreProductResponse) {
    core.completeStoreProduct(requestId, parseStoreProductResponse(response))
  }

  fun completeStoreHas(requestId: String, response: PNuxStoreHasResponse) {
    core.completeStoreHas(requestId, parseStoreHasResponse(response))
  }

  fun completeStoreStatus(requestId: String, status: String) {
    core.completeStoreStatus(requestId, status)
  }

  fun cancelAll(reason: String) {
    core.setEventSink(null)
    core.cancelAll(reason)
  }

  // MARK: - Event Dispatch

  private fun dispatchEvent(event: NuxBridgeEvent): Boolean {
    if (!scope.isActive || flutterApiProvider() == null) return false
    scope.launch {
      val api = flutterApiProvider() ?: return@launch
      when (event) {
        is NuxBridgeEvent.ExternCall -> api.onNuxExternCall(
          PNuxExternCallRequest(
            requestId = event.requestId,
            sessionId = event.sessionId,
            kind = event.kind,
            library = event.library,
            name = event.name,
            awaited = event.awaited,
            argumentsJson = NuxBridgeWire.encodeValueMapJson(event.args),
          ),
        ) { }

        is NuxBridgeEvent.StoreProduct -> api.onNuxStoreRequest(
          PNuxStoreRequest(
            requestId = event.requestId,
            sessionId = event.sessionId,
            operation = "product",
            productId = event.productId,
          ),
        ) { }

        is NuxBridgeEvent.StoreHas -> api.onNuxStoreRequest(
          PNuxStoreRequest(
            requestId = event.requestId,
            sessionId = event.sessionId,
            operation = "has",
            productId = event.productId,
          ),
        ) { }

        is NuxBridgeEvent.StorePurchase -> api.onNuxStoreRequest(
          PNuxStoreRequest(
            requestId = event.requestId,
            sessionId = event.sessionId,
            operation = "purchase",
            productId = event.productId,
          ),
        ) { }

        is NuxBridgeEvent.StoreRestore -> api.onNuxStoreRequest(
          PNuxStoreRequest(
            requestId = event.requestId,
            sessionId = event.sessionId,
            operation = "restore",
            productId = null,
          ),
        ) { }

        is NuxBridgeEvent.Outcome -> api.onNuxOutcome(
          encodeOutcome(event.sessionId, event.outcome),
        ) { }

        is NuxBridgeEvent.IntrinsicSize -> api.onNuxIntrinsicSize(
          PNuxIntrinsicSizeEvent(
            sessionId = event.sessionId,
            width = event.width,
            height = event.height,
          ),
        ) { }
      }
    }
    return true
  }

  // MARK: - Pigeon Conversion Helpers

  private fun parsePigeonExternKey(key: PNuxExternKey?): NuxExternKey? {
    val name = key?.name?.takeIf { it.isNotEmpty() } ?: return null
    return NuxExternKey(library = key.library?.takeIf { it.isNotEmpty() }, name = name)
  }

  private fun parseExternResult(result: PNuxExternResult): NuxExternResult =
    when (result.kind) {
      "ok" -> {
        val raw = result.valueJson?.takeIf { it.isNotEmpty() }
        if (raw == null) {
          NuxExternResult.Ok(null)
        } else {
          runCatching { NuxExternResult.Ok(NuxBridgeWire.parseValueJson(raw)) }
            .getOrElse { error ->
              NuxExternResult.Failure(
                code = NuxFailureCode.SHAPE,
                reason = "invalid_extern_value",
                message = error.message ?: "Malformed extern value.",
              )
            }
        }
      }

      "fields" -> {
        val raw = result.fieldsJson
        if (raw.isNullOrEmpty()) {
          NuxExternResult.Failure(
            code = NuxFailureCode.SHAPE,
            reason = "invalid_extern_fields",
            message = "Missing extern fields payload.",
          )
        } else {
          runCatching {
            val array = JSONArray(raw)
            val values = ArrayList<NuxValue>(array.length())
            for (i in 0 until array.length()) {
              values.add(NuxBridgeWire.parseValueJson(array.getJSONObject(i).toString()))
            }
            NuxExternResult.Fields(values)
          }.getOrElse { error ->
            NuxExternResult.Failure(
              code = NuxFailureCode.SHAPE,
              reason = "invalid_extern_fields",
              message = error.message ?: "Malformed extern fields payload.",
            )
          }
        }
      }

      else -> {
        val code = NuxFailureCode.entries.firstOrNull { it.wireValue == result.failureCode }
          ?: NuxFailureCode.ERROR
        NuxExternResult.Failure(
          code = code,
          reason = result.reason ?: "extern_failed",
          message = result.message ?: "Flutter extern handler failed.",
        )
      }
    }

  private fun parseStoreProductResponse(
    response: PNuxStoreProductResponse,
  ): Result<NuxStoreProduct?> {
    val errorCode = response.errorCode
    if (errorCode != null) {
      return Result.failure(NuxBridgeWire.parseStoreError(errorCode, response.errorMessage))
    }
    val product = response.product
    if (response.found != true || product == null ||
      product.id == null || product.title == null || product.price == null
    ) {
      return Result.success(null)
    }
    val offer = product.offer?.let { raw ->
      val kind = NuxStoreOfferKind.entries.firstOrNull { it.wireValue == raw.kind }
        ?: return@let null
      NuxStoreOffer(
        kind = kind,
        price = raw.price,
        period = raw.period,
        units = raw.units,
        periods = raw.periods,
        eligible = raw.eligible ?: true,
      )
    }
    return Result.success(
      NuxStoreProduct(
        id = product.id,
        title = product.title,
        price = product.price,
        period = product.period ?: "",
        perMonth = product.perMonth,
        owned = product.owned ?: false,
        offer = offer,
      ),
    )
  }

  private fun parseStoreHasResponse(response: PNuxStoreHasResponse): Result<Boolean> {
    val errorCode = response.errorCode
    if (errorCode != null) {
      return Result.failure(NuxBridgeWire.parseStoreError(errorCode, response.errorMessage))
    }
    return Result.success(response.owned ?: false)
  }

  private fun encodeOutcome(sessionId: String, outcome: NuxOutcome): PNuxOutcomeEvent =
    when (outcome) {
      NuxOutcome.Exited -> PNuxOutcomeEvent(sessionId = sessionId, kind = "exited")
      is NuxOutcome.Dismissed ->
        PNuxOutcomeEvent(sessionId = sessionId, kind = "dismissed", reason = outcome.reason)
      is NuxOutcome.Failed -> {
        val (code, message) = NuxBridgeWire.errorCodeAndMessage(outcome.error)
        PNuxOutcomeEvent(
          sessionId = sessionId,
          kind = "failed",
          reason = null,
          errorCode = code,
          errorMessage = message,
        )
      }
    }

  private fun toFlutterError(error: Throwable): FlutterError {
    if (error is FlutterError) return error
    val (code, message) = NuxBridgeWire.errorCodeAndMessage(error)
    return FlutterError(code, message, null)
  }
}

internal class FlutterNuxPlatformViewFactory(
  private val bridgeProvider: () -> FlutterNuxStandaloneBridge?,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
  override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
    val bridge = bridgeProvider() ?: return EmptyPlatformView(context)
    return bridge.createPlatformView(context, args)
  }
}

private class EmptyPlatformView(context: Context) : PlatformView {
  private val view = View(context)
  override fun getView(): View = view
  override fun dispose() = Unit
}

private class FlutterNuxPlatformView(
  private val sessionId: String,
  private val rootView: View,
  private val onDispose: (String) -> Unit,
) : PlatformView {
  override fun getView(): View = rootView
  override fun dispose() {
    onDispose(sessionId)
  }
}
