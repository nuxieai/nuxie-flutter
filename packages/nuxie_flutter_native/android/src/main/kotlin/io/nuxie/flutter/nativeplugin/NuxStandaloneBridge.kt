package io.nuxie.flutter.nativeplugin

import ai.nuxie.nux.NuxAppAdapter
import ai.nuxie.nux.NuxCachePolicy
import ai.nuxie.nux.NuxColorSchemeMode
import ai.nuxie.nux.NuxConfiguration
import ai.nuxie.nux.NuxDefaultAppAdapter
import ai.nuxie.nux.NuxError
import ai.nuxie.nux.NuxExternHandler
import ai.nuxie.nux.NuxExternKey
import ai.nuxie.nux.NuxExternResult
import ai.nuxie.nux.NuxFailureCode
import ai.nuxie.nux.NuxLoader
import ai.nuxie.nux.NuxOutcome
import ai.nuxie.nux.NuxPlayBillingAdapter
import ai.nuxie.nux.NuxPresentationHandle
import ai.nuxie.nux.NuxPresentationMode
import ai.nuxie.nux.NuxPresenter
import ai.nuxie.nux.NuxPublicKey
import ai.nuxie.nux.NuxSource
import ai.nuxie.nux.NuxStoreDelegate
import ai.nuxie.nux.NuxStoreError
import ai.nuxie.nux.NuxStoreOffer
import ai.nuxie.nux.NuxStoreOfferKind
import ai.nuxie.nux.NuxStoreProduct
import ai.nuxie.nux.NuxStorePurchaseStatus
import ai.nuxie.nux.NuxSurfaceView
import ai.nuxie.nux.NuxTrustPolicy
import ai.nuxie.nux.NuxValue
import android.app.Activity
import android.content.Context
import android.content.MutableContextWrapper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject

internal class FlutterNuxStandaloneBridge(
  private val applicationContext: Context,
  private val scope: CoroutineScope,
  private val activityProvider: () -> Activity?,
  private val flutterApiProvider: () -> PNuxieFlutterApi?,
  private val assetPathLookup: (assetKey: String, packageName: String?) -> String,
) {
  private sealed interface ActiveSession {
    data class Modal(
      val handle: NuxPresentationHandle,
      val useDefaultAppAdapter: Boolean,
      val storeMode: String,
    ) : ActiveSession

    data class Inline(
      val container: FrameLayout,
      val contextWrapper: MutableContextWrapper,
      val source: NuxSource,
      val initialResources: Map<String, NuxValue>,
      val startEvent: String?,
      val startArguments: Map<String, NuxValue>,
      val presentationMode: NuxPresentationMode,
      val persistenceFile: File?,
      val generation: AtomicInteger,
      @Volatile var boundActivity: Activity?,
      @Volatile var view: NuxSurfaceView,
      @Volatile var isDismissing: Boolean,
      val reactiveResources: MutableMap<String, NuxValue>,
      @Volatile var colorScheme: NuxColorSchemeMode,
      @Volatile var useDefaultAppAdapter: Boolean,
      @Volatile var storeMode: String,
      @Volatile var storeDelegate: NuxStoreDelegate?,
      @Volatile var orderedExternKeys: List<NuxExternKey>,
    ) : ActiveSession
  }

  private data class Pending<T>(
    val sessionId: String,
    val deferred: CompletableDeferred<T>,
  )

  private val loader = NuxLoader(applicationContext)
  private val sessions = ConcurrentHashMap<String, ActiveSession>()
  private val pendingExterns = ConcurrentHashMap<String, Pending<NuxExternResult>>()
  private val pendingStoreProducts =
    ConcurrentHashMap<String, Pending<Result<NuxStoreProduct?>>>()
  private val pendingStoreHas = ConcurrentHashMap<String, Pending<Result<Boolean>>>()
  private val pendingStoreStatuses =
    ConcurrentHashMap<String, Pending<NuxStorePurchaseStatus>>()

  fun preload(sourceJson: String, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching {
        val source = parseSource(JSONObject(sourceJson))
        loader.load(source, applicationContext)
        Unit
      }.onSuccess {
        callback(Result.success(Unit))
      }.onFailure { error ->
        callback(Result.failure(toFlutterError(error)))
      }
    }
  }

  fun present(startPayloadJson: String, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching {
        val parsed = parseSessionStart(JSONObject(startPayloadJson))
        val hostActivity = activityProvider()
          ?: throw FlutterError(
            "noHostActivity",
            "No active Android Activity is available to present Nux.",
            null,
          )
        val handle = NuxPresenter.present(
          activity = hostActivity,
          source = parsed.source,
          configuration = parsed.configuration,
        )
        if (!parsed.outcomeFired.get()) {
          sessions[parsed.sessionId] = ActiveSession.Modal(
            handle = handle,
            useDefaultAppAdapter = parsed.useDefaultAppAdapter,
            storeMode = parsed.storeMode,
          )
        }
        Unit
      }.onSuccess {
        callback(Result.success(Unit))
      }.onFailure { error ->
        callback(Result.failure(toFlutterError(error)))
      }
    }
  }

  fun createPlatformView(context: Context, arguments: Any?): PlatformView {
    val payloadJson = arguments as? String ?: return EmptyPlatformView(context)
    return try {
      val generation = AtomicInteger(0)
      val parsed = parseSessionStart(JSONObject(payloadJson), generation)
      val hostActivity = activityProvider()?.takeUnless { it.isDestroyed }
      val contextWrapper = MutableContextWrapper(hostActivity ?: context)
      val container = FrameLayout(contextWrapper)
      val surfaceView = NuxSurfaceView(contextWrapper)
      container.addView(
        surfaceView,
        FrameLayout.LayoutParams(
          ViewGroup.LayoutParams.MATCH_PARENT,
          ViewGroup.LayoutParams.MATCH_PARENT,
        ),
      )
      sessions[parsed.sessionId] = ActiveSession.Inline(
        container = container,
        contextWrapper = contextWrapper,
        source = parsed.source,
        initialResources = LinkedHashMap(parsed.initialResources),
        startEvent = parsed.startEvent,
        startArguments = parsed.startArguments,
        presentationMode = parsed.presentationMode,
        persistenceFile = parsed.persistenceFile,
        generation = generation,
        boundActivity = hostActivity,
        view = surfaceView,
        isDismissing = false,
        reactiveResources = LinkedHashMap(),
        colorScheme = parsed.colorScheme,
        useDefaultAppAdapter = parsed.useDefaultAppAdapter,
        storeMode = parsed.storeMode,
        storeDelegate = parsed.storeDelegate,
        orderedExternKeys = parsed.orderedExternKeys,
      )
      surfaceView.load(parsed.source, parsed.configuration)
      FlutterNuxPlatformView(
        sessionId = parsed.sessionId,
        rootView = container,
        onDispose = { sessionId -> disposeView(sessionId) },
      )
    } catch (error: Throwable) {
      val sessionId = runCatching {
        JSONObject(payloadJson).optString("sessionId", "").takeIf { it.isNotEmpty() }
      }.getOrNull()
      if (sessionId != null) {
        val (code, message) = errorCodeAndMessage(error)
        emitOutcome(
          PNuxOutcomeEvent(
            sessionId = sessionId,
            kind = "failed",
            reason = null,
            errorCode = code,
            errorMessage = message,
          ),
        )
      }
      EmptyPlatformView(context)
    }
  }

  fun updateHostActivity(newActivity: Activity?) {
    scope.launch {
      for ((sessionId, session) in sessions.entries) {
        if (session !is ActiveSession.Inline) continue
        if (newActivity == null) {
          session.boundActivity = null
          session.contextWrapper.baseContext = applicationContext
          continue
        }
        if (session.isDismissing || session.boundActivity === newActivity) continue
        session.contextWrapper.baseContext = newActivity
        session.boundActivity = newActivity
        val nextGen = session.generation.incrementAndGet()
        val oldView = session.view
        runCatching { oldView.teardown() }
        session.container.removeView(oldView)
        val rebuiltView = NuxSurfaceView(session.contextWrapper)
        session.container.addView(
          rebuiltView,
          FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
          ),
        )
        session.view = rebuiltView
        val config = NuxConfiguration(
          resources = LinkedHashMap(session.initialResources),
          startEvent = session.startEvent,
          startArguments = session.startArguments,
          presentationMode = session.presentationMode,
          colorScheme = session.colorScheme,
          persistenceFile = session.persistenceFile,
          loader = loader,
          app = if (session.useDefaultAppAdapter) NuxDefaultAppAdapter() else null,
          store = session.storeDelegate,
          sendHandlers = makeExternHandlers(sessionId, "send", session.orderedExternKeys),
          sourceHandlers = makeExternHandlers(sessionId, "source", session.orderedExternKeys),
          onOutcome = { outcome ->
            if (session.generation.get() != nextGen) return@NuxConfiguration
            sessions.remove(sessionId)
            cancelPending(sessionId, "session_ended")
            emitOutcome(encodeOutcome(sessionId, outcome))
          },
        )
        rebuiltView.load(session.source, config)
        if (session.reactiveResources.isNotEmpty()) {
          // Replay reactive patches via updateResources so invalid values remain non-fatal.
          rebuiltView.updateResources(LinkedHashMap(session.reactiveResources))
        }
      }
    }
  }

  fun handleBackPress(sessionId: String, callback: (Result<Boolean>) -> Unit) {
    scope.launch {
      val handled = (sessions[sessionId] as? ActiveSession.Inline)?.view?.handleBackPress() == true
      callback(Result.success(handled))
    }
  }

  fun updateResources(sessionId: String, resourcesJson: String) {
    val resources = parseValueMap(JSONObject(resourcesJson))
    scope.launch {
      when (val session = sessions[sessionId]) {
        is ActiveSession.Modal -> session.handle.updateResources(resources)
        is ActiveSession.Inline -> {
          session.reactiveResources.putAll(resources)
          session.view.updateResources(resources)
        }
        null -> Unit
      }
    }
  }

  fun setColorScheme(sessionId: String, colorScheme: String) {
    val mode = parseColorScheme(colorScheme)
    scope.launch {
      when (val session = sessions[sessionId]) {
        is ActiveSession.Modal -> session.handle.setColorScheme(mode)
        is ActiveSession.Inline -> {
          session.colorScheme = mode
          session.view.setColorScheme(mode)
        }
        null -> Unit
      }
    }
  }

  fun updateHandlers(
    sessionId: String,
    sendKeys: List<PNuxExternKey?>,
    sourceKeys: List<PNuxExternKey?>,
    useDefaultAppAdapter: Boolean,
    storeMode: String,
  ) {
    validateStoreMode(storeMode)
    val session = sessions[sessionId]
    if (session is ActiveSession.Modal) {
      if (session.useDefaultAppAdapter != useDefaultAppAdapter || session.storeMode != storeMode) {
        throw FlutterError(
          "unsupportedOperation",
          "Android modal Nux presentations do not support changing app or store adapters after start; use inline NuxView.",
          null,
        )
      }
    }
    val orderedKeys = uniqueOrderedKeys(
      sendKeys.mapNotNull(::parsePigeonExternKey),
      sourceKeys.mapNotNull(::parsePigeonExternKey),
    )
    // Register the union of keys in both maps so native router fallback never flips call-site `awaited` polarity.
    val sendHandlers = makeExternHandlers(sessionId = sessionId, kind = "send", keys = orderedKeys)
    val sourceHandlers = makeExternHandlers(sessionId = sessionId, kind = "source", keys = orderedKeys)
    val appAdapter: NuxAppAdapter? = if (useDefaultAppAdapter) NuxDefaultAppAdapter() else null

    scope.launch {
      when (val active = sessions[sessionId]) {
        is ActiveSession.Modal ->
          active.handle.updateHandlers(sendHandlers, sourceHandlers)
        is ActiveSession.Inline -> {
          active.useDefaultAppAdapter = useDefaultAppAdapter
          active.orderedExternKeys = orderedKeys
          val storeDelegate = if (active.storeMode == storeMode) {
            active.storeDelegate
          } else {
            makeStoreDelegate(sessionId, storeMode).also { created ->
              active.storeMode = storeMode
              active.storeDelegate = created
            }
          }
          active.view.updateAdapters(sendHandlers, sourceHandlers, appAdapter, storeDelegate)
        }
        null -> Unit
      }
    }
  }

  fun dismiss(sessionId: String, reason: String?, callback: (Result<Unit>) -> Unit) {
    scope.launch {
      runCatching {
        val session = sessions[sessionId]
        when (session) {
          is ActiveSession.Modal -> session.handle.dismiss(reason)
          is ActiveSession.Inline -> {
            session.isDismissing = true
            session.view.dismiss(reason)
          }
          null -> Unit
        }
        if (session != null) {
          sessions.remove(sessionId, session)
        }
        cancelPending(sessionId, reason ?: "dismissed")
      }.onSuccess {
        callback(Result.success(Unit))
      }.onFailure { error ->
        callback(Result.failure(toFlutterError(error)))
      }
    }
  }

  fun disposeView(sessionId: String) {
    val removed = sessions.remove(sessionId)
    if (removed is ActiveSession.Inline) {
      scope.launch {
        removed.contextWrapper.baseContext = applicationContext
        removed.boundActivity = null
        removed.view.teardown()
      }
    }
    cancelPending(sessionId, "view_disposed")
  }

  fun completeExternCall(requestId: String, result: PNuxExternResult) {
    pendingExterns.remove(requestId)?.deferred?.complete(parseExternResult(result))
  }

  fun completeStoreProduct(requestId: String, response: PNuxStoreProductResponse) {
    pendingStoreProducts.remove(requestId)?.deferred?.complete(parseStoreProductResponse(response))
  }

  fun completeStoreHas(requestId: String, response: PNuxStoreHasResponse) {
    pendingStoreHas.remove(requestId)?.deferred?.complete(parseStoreHasResponse(response))
  }

  fun completeStoreStatus(requestId: String, status: String) {
    pendingStoreStatuses.remove(requestId)?.deferred?.complete(parseStorePurchaseStatus(status))
  }

  fun cancelAll(reason: String) {
    val active = sessions.values.toList()
    sessions.clear()
    pendingExterns.values.forEach {
      it.deferred.complete(
        NuxExternResult.Failure(
          code = NuxFailureCode.REFUSED,
          reason = reason,
          message = "Flutter bridge detached.",
        ),
      )
    }
    pendingExterns.clear()
    pendingStoreProducts.values.forEach {
      it.deferred.complete(Result.failure(NuxStoreError.Other(reason)))
    }
    pendingStoreProducts.clear()
    pendingStoreHas.values.forEach {
      it.deferred.complete(Result.failure(NuxStoreError.Other(reason)))
    }
    pendingStoreHas.clear()
    pendingStoreStatuses.values.forEach {
      it.deferred.complete(NuxStorePurchaseStatus.FAILED)
    }
    pendingStoreStatuses.clear()
    if (active.isNotEmpty()) {
      // Run teardown/modal dismissal on an independent scope because plugin detach cancels `scope` immediately.
      val cleanupScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
      cleanupScope.launch {
        try {
          for (session in active) {
            when (session) {
              is ActiveSession.Modal -> runCatching { session.handle.dismiss(reason) }
              is ActiveSession.Inline -> runCatching {
                session.contextWrapper.baseContext = applicationContext
                session.boundActivity = null
                session.view.teardown()
              }
            }
          }
        } finally {
          cleanupScope.cancel()
        }
      }
    }
  }

  private fun cancelPending(sessionId: String, reason: String) {
    val externIter = pendingExterns.entries.iterator()
    while (externIter.hasNext()) {
      val entry = externIter.next()
      if (entry.value.sessionId == sessionId) {
        externIter.remove()
        entry.value.deferred.complete(
          NuxExternResult.Failure(
            code = NuxFailureCode.REFUSED,
            reason = reason,
            message = "Standalone Nux session ended.",
          ),
        )
      }
    }
    val prodIter = pendingStoreProducts.entries.iterator()
    while (prodIter.hasNext()) {
      val entry = prodIter.next()
      if (entry.value.sessionId == sessionId) {
        prodIter.remove()
        entry.value.deferred.complete(Result.failure(NuxStoreError.Other(reason)))
      }
    }
    val hasIter = pendingStoreHas.entries.iterator()
    while (hasIter.hasNext()) {
      val entry = hasIter.next()
      if (entry.value.sessionId == sessionId) {
        hasIter.remove()
        entry.value.deferred.complete(Result.failure(NuxStoreError.Other(reason)))
      }
    }
    val statusIter = pendingStoreStatuses.entries.iterator()
    while (statusIter.hasNext()) {
      val entry = statusIter.next()
      if (entry.value.sessionId == sessionId) {
        statusIter.remove()
        entry.value.deferred.complete(NuxStorePurchaseStatus.FAILED)
      }
    }
  }

  // MARK: - Extern & Store Dispatch

  private suspend fun invokeExtern(
    sessionId: String,
    kind: String,
    key: NuxExternKey,
    arguments: Map<String, NuxValue>,
  ): NuxExternResult {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<NuxExternResult>()
    pendingExterns[requestId] = Pending(sessionId, deferred)
    val request = PNuxExternCallRequest(
      requestId = requestId,
      sessionId = sessionId,
      kind = kind,
      library = key.library,
      name = key.name,
      awaited = kind == "source",
      argumentsJson = encodeValueMapJson(arguments),
    )
    scope.launch { flutterApiProvider()?.onNuxExternCall(request) { } }
    return try {
      withTimeoutOrNull(30_000L) { deferred.await() }
        ?: NuxExternResult.Failure(
          code = NuxFailureCode.TIMEOUT,
          reason = "extern_timeout",
          message = "Flutter handler for ${key.displayName} timed out.",
        )
    } finally {
      pendingExterns.remove(requestId)
    }
  }

  private suspend fun requestStoreProduct(
    sessionId: String,
    productId: String,
  ): NuxStoreProduct? {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<Result<NuxStoreProduct?>>()
    pendingStoreProducts[requestId] = Pending(sessionId, deferred)
    val request = PNuxStoreRequest(
      requestId = requestId,
      sessionId = sessionId,
      operation = "product",
      productId = productId,
    )
    scope.launch { flutterApiProvider()?.onNuxStoreRequest(request) { } }
    val result = try {
      withTimeoutOrNull(30_000L) { deferred.await() }
        ?: Result.failure(NuxStoreError.Timeout())
    } finally {
      pendingStoreProducts.remove(requestId)
    }
    return result.getOrThrow()
  }

  private suspend fun requestStoreHas(sessionId: String, productId: String): Boolean {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<Result<Boolean>>()
    pendingStoreHas[requestId] = Pending(sessionId, deferred)
    val request = PNuxStoreRequest(
      requestId = requestId,
      sessionId = sessionId,
      operation = "has",
      productId = productId,
    )
    scope.launch { flutterApiProvider()?.onNuxStoreRequest(request) { } }
    val result = try {
      withTimeoutOrNull(30_000L) { deferred.await() }
        ?: Result.failure(NuxStoreError.Timeout())
    } finally {
      pendingStoreHas.remove(requestId)
    }
    return result.getOrThrow()
  }

  private suspend fun requestStoreStatus(
    sessionId: String,
    operation: String,
    productId: String?,
  ): NuxStorePurchaseStatus {
    val requestId = UUID.randomUUID().toString()
    val deferred = CompletableDeferred<NuxStorePurchaseStatus>()
    pendingStoreStatuses[requestId] = Pending(sessionId, deferred)
    val request = PNuxStoreRequest(
      requestId = requestId,
      sessionId = sessionId,
      operation = operation,
      productId = productId,
    )
    scope.launch { flutterApiProvider()?.onNuxStoreRequest(request) { } }
    return try {
      withTimeoutOrNull(120_000L) { deferred.await() } ?: NuxStorePurchaseStatus.FAILED
    } finally {
      pendingStoreStatuses.remove(requestId)
    }
  }

  private fun emitOutcome(event: PNuxOutcomeEvent) {
    scope.launch { flutterApiProvider()?.onNuxOutcome(event) { } }
  }

  // MARK: - Wire Decoding

  private data class ParsedSessionStart(
    val sessionId: String,
    val source: NuxSource,
    val configuration: NuxConfiguration,
    val initialResources: Map<String, NuxValue>,
    val startEvent: String?,
    val startArguments: Map<String, NuxValue>,
    val presentationMode: NuxPresentationMode,
    val colorScheme: NuxColorSchemeMode,
    val persistenceFile: File?,
    val useDefaultAppAdapter: Boolean,
    val storeMode: String,
    val storeDelegate: NuxStoreDelegate?,
    val orderedExternKeys: List<NuxExternKey>,
    val outcomeFired: AtomicBoolean,
  )

  private fun parseSessionStart(
    payload: JSONObject,
    generation: AtomicInteger? = null,
  ): ParsedSessionStart {
    val sessionId = payload.optString("sessionId", "")
    if (sessionId.isEmpty()) {
      throw FlutterError("invalidConfiguration", "Missing standalone sessionId.", null)
    }
    val sourceObj = payload.optJSONObject("source")
      ?: throw FlutterError("invalidConfiguration", "Missing standalone source.", null)
    val source = parseSource(sourceObj)
    val resources = payload.optJSONObject("resources")?.let(::parseValueMap) ?: emptyMap()
    val startEvent = payload.optString("startEvent", "").takeIf { it.isNotEmpty() }
    val startArguments =
      payload.optJSONObject("startArguments")?.let(::parseValueMap) ?: emptyMap()
    val presentationMode = parsePresentationMode(
      payload.optString("presentationMode", "automatic"),
    )
    val colorScheme = parseColorScheme(payload.optString("colorScheme", "system"))
    val persistenceFile = payload.optString("persistencePath", "")
      .takeIf { it.isNotEmpty() }
      ?.let(::File)
    val useDefaultAppAdapter = payload.optBoolean("useDefaultAppAdapter", true)
    val storeMode = payload.optString("storeMode", "default")
    val storeDelegate = makeStoreDelegate(sessionId, storeMode)
    val sendKeys = parseWireExternKeys(payload.optJSONArray("sendKeys"))
    val sourceKeys = parseWireExternKeys(payload.optJSONArray("sourceKeys"))
    val orderedKeys = uniqueOrderedKeys(sendKeys, sourceKeys)
    val outcomeFired = AtomicBoolean(false)
    val expectedGeneration = generation?.get() ?: 0

    val configuration = NuxConfiguration(
      resources = resources,
      startEvent = startEvent,
      startArguments = startArguments,
      presentationMode = presentationMode,
      colorScheme = colorScheme,
      persistenceFile = persistenceFile,
      loader = loader,
      app = if (useDefaultAppAdapter) NuxDefaultAppAdapter() else null,
      store = storeDelegate,
      // Register the union of keys in both maps so native router fallback never flips call-site `awaited` polarity.
      sendHandlers = makeExternHandlers(sessionId, "send", orderedKeys),
      sourceHandlers = makeExternHandlers(sessionId, "source", orderedKeys),
      onOutcome = { outcome ->
        if (generation != null && generation.get() != expectedGeneration) return@NuxConfiguration
        outcomeFired.set(true)
        sessions.remove(sessionId)
        cancelPending(sessionId, "session_ended")
        emitOutcome(encodeOutcome(sessionId, outcome))
      },
    )
    return ParsedSessionStart(
      sessionId = sessionId,
      source = source,
      configuration = configuration,
      initialResources = resources,
      startEvent = startEvent,
      startArguments = startArguments,
      presentationMode = presentationMode,
      colorScheme = colorScheme,
      persistenceFile = persistenceFile,
      useDefaultAppAdapter = useDefaultAppAdapter,
      storeMode = storeMode,
      storeDelegate = storeDelegate,
      orderedExternKeys = orderedKeys,
      outcomeFired = outcomeFired,
    )
  }

  private fun uniqueOrderedKeys(
    first: List<NuxExternKey>,
    second: List<NuxExternKey>,
  ): List<NuxExternKey> {
    val result = LinkedHashSet<NuxExternKey>(first.size + second.size)
    result.addAll(first)
    result.addAll(second)
    return result.toList()
  }

  private fun validateStoreMode(storeMode: String) {
    if (storeMode != "default" && storeMode != "disabled" && storeMode != "custom") {
      throw FlutterError("invalidConfiguration", "Unknown storeMode '$storeMode'.", null)
    }
  }

  private fun makeExternHandlers(
    sessionId: String,
    kind: String,
    keys: List<NuxExternKey>,
  ): Map<NuxExternKey, NuxExternHandler> {
    val handlers = LinkedHashMap<NuxExternKey, NuxExternHandler>(keys.size)
    for (key in keys) {
      handlers[key] = NuxExternHandler { arguments ->
        invokeExtern(sessionId, kind, key, arguments)
      }
    }
    return handlers
  }

  private fun makeStoreDelegate(sessionId: String, storeMode: String): NuxStoreDelegate? =
    when (storeMode) {
      "default" -> NuxPlayBillingAdapter()
      "disabled" -> null
      "custom" -> object : NuxStoreDelegate {
        override suspend fun product(id: String): NuxStoreProduct? =
          requestStoreProduct(sessionId, id)

        override suspend fun has(id: String): Boolean =
          requestStoreHas(sessionId, id)

        override suspend fun purchase(productId: String): NuxStorePurchaseStatus =
          requestStoreStatus(sessionId, "purchase", productId)

        override suspend fun restore(): NuxStorePurchaseStatus =
          requestStoreStatus(sessionId, "restore", null)
      }
      else -> throw FlutterError("invalidConfiguration", "Unknown storeMode '$storeMode'.", null)
    }

  private fun parseSource(obj: JSONObject): NuxSource = when (val kind = obj.optString("kind", "")) {
    "app_bundle" -> {
      val name = obj.optString("name", "")
      if (name.isEmpty()) {
        throw FlutterError("invalidConfiguration", "Missing app_bundle name.", null)
      }
      NuxSource.Asset(assetPath = name, trust = NuxTrustPolicy.AppBundle)
    }
    "flutter_asset" -> {
      val assetKey = obj.optString("assetKey", "")
      if (assetKey.isEmpty()) {
        throw FlutterError("invalidConfiguration", "Missing flutter_asset assetKey.", null)
      }
      val pkg = obj.optString("package", "").takeIf { it.isNotEmpty() }
      val resolved = assetPathLookup(assetKey, pkg)
      NuxSource.Asset(assetPath = resolved, trust = NuxTrustPolicy.AppBundle)
    }
    "directory" -> {
      val path = obj.optString("path", "")
      if (path.isEmpty()) {
        throw FlutterError("invalidConfiguration", "Missing directory path.", null)
      }
      val trust = parseTrustPolicy(obj.optJSONObject("trust"))
      NuxSource.Directory(directory = File(path), trust = trust)
    }
    "archive" -> {
      val path = obj.optString("path", "")
      if (path.isEmpty()) {
        throw FlutterError("invalidConfiguration", "Missing archive path.", null)
      }
      val trust = parseTrustPolicy(obj.optJSONObject("trust"))
      NuxSource.Archive(file = File(path), trust = trust)
    }
    "remote" -> {
      val url = obj.optString("url", "")
      if (url.isEmpty()) {
        throw FlutterError("invalidURL", "Missing remote NuxSource URL.", null)
      }
      val trust = parseTrustPolicy(obj.optJSONObject("trust"))
      val cache = parseCachePolicy(obj.optString("cachePolicy", "cache_first_then_refresh"))
      NuxSource.Remote(url = url, trust = trust, cachePolicy = cache)
    }
    else -> throw FlutterError("invalidConfiguration", "Unsupported NuxSource kind '$kind'.", null)
  }

  private fun parseTrustPolicy(obj: JSONObject?): NuxTrustPolicy {
    val kind = obj?.optString("kind", "") ?: ""
    return when (kind) {
      "app_bundle" -> NuxTrustPolicy.AppBundle
      "development" -> NuxTrustPolicy.Development(
        allowLoopbackHttp = obj!!.optBoolean("allowLoopbackHttp", true),
      )
      "unsigned_remote_unsafe" -> NuxTrustPolicy.UnsignedRemoteUnsafe
      "signed" -> {
        val rawKeys = obj!!.optJSONArray("publicKeys")
          ?: throw FlutterError("invalidTrustPolicy", "Signed policy requires publicKeys.", null)
        val keys = ArrayList<NuxPublicKey>(rawKeys.length())
        for (i in 0 until rawKeys.length()) {
          val entry = rawKeys.getJSONObject(i)
          val id = entry.optString("id", "").takeIf { it.isNotEmpty() }
          val keyText = entry.optString("key", "")
          keys.add(NuxPublicKey.parse(keyText, id = id))
        }
        val bundleId = obj.optString("bundleId", "")
        val minimumVersion = if (obj.has("minimumVersion") && !obj.isNull("minimumVersion")) {
          obj.getLong("minimumVersion")
        } else {
          null
        }
        val enforceExpiration = obj.optBoolean("enforceExpiration", true)
        val clockSkewMs = obj.optLong(
          "clockSkewToleranceMs",
          NuxTrustPolicy.Signed.DEFAULT_CLOCK_SKEW_MILLIS,
        )
        val enforceMonotonic = obj.optBoolean("enforceMonotonicVersion", false)
        val antiRollbackTrustDomain = obj.optString("antiRollbackTrustDomain", "").trim()
        if (enforceMonotonic && antiRollbackTrustDomain.isNotEmpty()) {
          throw FlutterError(
            "unsupportedOperation",
            "Pinned nuxie-android NuxTrustPolicy.Signed does not support explicit antiRollbackTrustDomain; omit antiRollbackTrustDomain or update nuxie-android.",
            null,
          )
        }
        val watermarkFile = obj.optString("watermarkStoragePath", "")
          .takeIf { it.isNotEmpty() }
          ?.let(::File)
        NuxTrustPolicy.Signed(
          publicKeys = keys,
          bundleId = bundleId,
          minimumVersion = minimumVersion,
          enforceExpiration = enforceExpiration,
          clockSkewToleranceMillis = clockSkewMs,
          enforceMonotonicVersion = enforceMonotonic,
          watermarkStoreFile = watermarkFile,
        )
      }
      else -> throw FlutterError("invalidTrustPolicy", "Unknown NuxTrustPolicy kind '$kind'.", null)
    }
  }

  private fun parseCachePolicy(value: String): NuxCachePolicy = when (value) {
    "cache_first_then_refresh" -> NuxCachePolicy.CACHE_FIRST_THEN_REFRESH
    "network_first_with_fallback" -> NuxCachePolicy.NETWORK_FIRST_WITH_FALLBACK
    "cache_only" -> NuxCachePolicy.CACHE_ONLY
    else -> throw FlutterError("invalidConfiguration", "Unknown NuxCachePolicy '$value'.", null)
  }

  private fun parsePresentationMode(value: String): NuxPresentationMode = when (value) {
    "automatic" -> NuxPresentationMode.AUTOMATIC
    "inline_only" -> NuxPresentationMode.INLINE_ONLY
    "native_modals" -> NuxPresentationMode.NATIVE_MODALS
    else -> throw FlutterError("invalidConfiguration", "Unknown NuxPresentationMode '$value'.", null)
  }

  private fun parseColorScheme(value: String): NuxColorSchemeMode = when (value) {
    "system" -> NuxColorSchemeMode.SYSTEM
    "light" -> NuxColorSchemeMode.LIGHT
    "dark" -> NuxColorSchemeMode.DARK
    else -> throw FlutterError("invalidConfiguration", "Unknown NuxColorSchemeMode '$value'.", null)
  }

  private fun parseWireExternKeys(array: JSONArray?): List<NuxExternKey> {
    if (array == null) return emptyList()
    val result = ArrayList<NuxExternKey>(array.length())
    for (i in 0 until array.length()) {
      val entry = array.getJSONObject(i)
      val name = entry.optString("name", "")
      if (name.isEmpty()) {
        throw FlutterError("invalidConfiguration", "Extern key requires a non-empty name.", null)
      }
      val library = entry.optString("library", "").takeIf { it.isNotEmpty() }
      result.add(NuxExternKey(library = library, name = name))
    }
    return result
  }

  private fun parsePigeonExternKey(key: PNuxExternKey?): NuxExternKey? {
    val name = key?.name?.takeIf { it.isNotEmpty() } ?: return null
    return NuxExternKey(library = key.library?.takeIf { it.isNotEmpty() }, name = name)
  }

  private fun parseValueMap(obj: JSONObject): Map<String, NuxValue> {
    val result = LinkedHashMap<String, NuxValue>(obj.length())
    val keys = obj.keys()
    while (keys.hasNext()) {
      val key = keys.next()
      result[key] = parseValue(obj.getJSONObject(key), depth = 0)
    }
    return result
  }

  private fun parseValue(obj: JSONObject, depth: Int): NuxValue {
    if (depth > 64) {
      throw FlutterError("invalidValue", "NuxValue exceeds maximum nesting depth.", null)
    }
    return when (val tag = obj.optString("t", "")) {
      "null" -> NuxValue.Null
      "bool" -> NuxValue.Bool(obj.getBoolean("v"))
      "number" -> {
        val value = obj.getDouble("v")
        if (!value.isFinite()) {
          throw FlutterError("invalidValue", "Non-finite number in tagged NuxValue.", null)
        }
        NuxValue.Number(value)
      }
      "string" -> NuxValue.StringValue(obj.getString("v"))
      "duration_ms" -> NuxValue.DurationMillis(obj.getLong("v"))
      "moment_ms" -> NuxValue.MomentMillis(obj.getLong("v"))
      "list" -> {
        val array = obj.getJSONArray("v")
        val items = ArrayList<NuxValue>(array.length())
        for (i in 0 until array.length()) {
          items.add(parseValue(array.getJSONObject(i), depth + 1))
        }
        NuxValue.ListValue(items)
      }
      "record" -> {
        val fieldsObj = obj.getJSONObject("v")
        val fields = LinkedHashMap<String, NuxValue>(fieldsObj.length())
        val iter = fieldsObj.keys()
        while (iter.hasNext()) {
          val k = iter.next()
          fields[k] = parseValue(fieldsObj.getJSONObject(k), depth + 1)
        }
        NuxValue.Record(fields)
      }
      else -> throw FlutterError("invalidValue", "Unknown tagged NuxValue tag '$tag'.", null)
    }
  }

  private fun encodeValue(value: NuxValue): JSONObject = when (value) {
    NuxValue.Null -> JSONObject().put("t", "null")
    is NuxValue.Bool -> JSONObject().put("t", "bool").put("v", value.value)
    is NuxValue.Number -> JSONObject().put("t", "number").put(
      "v",
      if (value.value.isFinite()) value.value else 0.0,
    )
    is NuxValue.StringValue -> JSONObject().put("t", "string").put("v", value.value)
    is NuxValue.DurationMillis -> JSONObject().put("t", "duration_ms").put("v", value.milliseconds)
    is NuxValue.MomentMillis -> JSONObject().put("t", "moment_ms").put("v", value.milliseconds)
    is NuxValue.ListValue -> {
      val array = JSONArray()
      for (item in value.items) array.put(encodeValue(item))
      JSONObject().put("t", "list").put("v", array)
    }
    is NuxValue.Record -> {
      val obj = JSONObject()
      for ((k, v) in value.fields) obj.put(k, encodeValue(v))
      JSONObject().put("t", "record").put("v", obj)
    }
  }

  private fun encodeValueMapJson(values: Map<String, NuxValue>): String {
    val obj = JSONObject()
    for ((key, value) in values) {
      obj.put(key, encodeValue(value))
    }
    return obj.toString()
  }

  private fun parseExternResult(result: PNuxExternResult): NuxExternResult =
    when (result.kind) {
      "ok" -> {
        val raw = result.valueJson?.takeIf { it.isNotEmpty() }
        if (raw == null) {
          NuxExternResult.Ok(null)
        } else {
          runCatching { NuxExternResult.Ok(parseValue(JSONObject(raw), depth = 0)) }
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
              values.add(parseValue(array.getJSONObject(i), depth = 0))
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
      return Result.failure(parseStoreError(errorCode, response.errorMessage))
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
      return Result.failure(parseStoreError(errorCode, response.errorMessage))
    }
    return Result.success(response.owned ?: false)
  }

  private fun parseStoreError(code: String, message: String?): NuxStoreError = when (code) {
    "offline" -> NuxStoreError.Offline(message ?: "You're offline.")
    "timeout" -> NuxStoreError.Timeout(message ?: "The store did not answer in time.")
    else -> NuxStoreError.Other(message ?: "Store lookup failed.")
  }

  private fun parseStorePurchaseStatus(raw: String): NuxStorePurchaseStatus =
    NuxStorePurchaseStatus.entries.firstOrNull { it.wireValue == raw }
      ?: NuxStorePurchaseStatus.FAILED

  private fun encodeOutcome(sessionId: String, outcome: NuxOutcome): PNuxOutcomeEvent =
    when (outcome) {
      NuxOutcome.Exited -> PNuxOutcomeEvent(sessionId = sessionId, kind = "exited")
      is NuxOutcome.Dismissed ->
        PNuxOutcomeEvent(sessionId = sessionId, kind = "dismissed", reason = outcome.reason)
      is NuxOutcome.Failed -> {
        val (code, message) = errorCodeAndMessage(outcome.error)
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
    val (code, message) = errorCodeAndMessage(error)
    return FlutterError(code, message, null)
  }

  private fun errorCodeAndMessage(error: Throwable): Pair<String, String> {
    if (error is FlutterError) return error.code to (error.message ?: "Standalone Nux error.")
    if (error is NuxError) {
      val code = when (error) {
        is NuxError.BundleNotFound -> "bundleNotFound"
        is NuxError.BoundaryEscape -> "outsideAppBundle"
        is NuxError.InvalidManifest -> "invalidManifest"
        is NuxError.InvalidTrustPolicy -> "invalidTrustPolicy"
        is NuxError.UnsupportedPlanFormat -> "unsupportedPlanFormat"
        is NuxError.UnsupportedEngineApi -> "unsupportedEngineApi"
        is NuxError.SignatureRequired -> "missingSignature"
        is NuxError.SignatureInvalid -> "invalidSignature"
        is NuxError.PublicKeyInvalid -> "invalidPublicKey"
        is NuxError.BundleIdMismatch -> "bundleIdMismatch"
        is NuxError.VersionRollback -> "rollbackRejected"
        is NuxError.ManifestExpired -> "expired"
        is NuxError.IntegrityMismatch -> "integrityMismatch"
        is NuxError.AssetNotFound -> "assetNotFound"
        is NuxError.UnsupportedMediaType -> "unsupportedMediaType"
        is NuxError.LimitExceeded -> "limitExceeded"
        is NuxError.InvalidArchive -> "invalidArchive"
        is NuxError.UntrustedFeature -> "untrustedFeature"
        is NuxError.NetworkError -> "networkError"
        is NuxError.Offline -> "offline"
        is NuxError.InvalidValue -> "invalidValue"
        is NuxError.StartFailed -> "startFailed"
        is NuxError.MachineFault -> error.code
        is NuxError.UnsupportedPlatform -> "unsupportedPlatform"
        is NuxError.IoError -> "ioError"
      }
      return code to (error.message ?: code)
    }
    return "nuxError" to (error.message ?: error.toString())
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
