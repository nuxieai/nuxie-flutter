import Foundation

#if os(iOS)
import Flutter
import UIKit
#endif

#if os(iOS) && canImport(Nux)
import Nux

/// Zero-cloud standalone bridge hosting `NuxLoader`, `NuxPresenter`,
/// `NuxViewController` (via `FlutterPlatformView`), and async `(library, name)`
/// extern + `NuxStoreDelegate` request/reply correlation.
final class FlutterNuxStandaloneBridge: @unchecked Sendable {
  private struct ModalSession {
    let handle: NuxPresentationHandle
    var resources: [String: NuxValue]
    var requestedDismissReason: String?
  }

  private struct InlineSession {
    let viewController: NuxViewController
    var resources: [String: NuxValue]
    var storeMode: String
    var storeDelegate: (any NuxStoreDelegate)?
    var requestedDismissReason: String?
  }

  private enum ActiveSession {
    case modal(ModalSession)
    case inline(InlineSession)
  }

  private struct ModalMetadata {
    let colorScheme: NuxColorSchemeMode
    let registeredExternKeys: Set<NuxExternKey>
    let useDefaultAppAdapter: Bool
    let storeMode: String
  }

  private final class OutcomeFlag: @unchecked Sendable {
    var finished = false
  }

  private struct PendingExtern {
    let sessionId: String
    let continuation: CheckedContinuation<NuxExternResult, Never>
  }

  private struct PendingStoreProduct {
    let sessionId: String
    let continuation: CheckedContinuation<Result<NuxStoreProduct?, Error>, Never>
  }

  private struct PendingStoreHas {
    let sessionId: String
    let continuation: CheckedContinuation<Result<Bool, Error>, Never>
  }

  private struct PendingStoreStatus {
    let sessionId: String
    let continuation: CheckedContinuation<NuxStorePurchaseStatus, Never>
  }

  private let flutterApi: PNuxieFlutterApi
  private let lookupAsset: (String, String?) -> String
  private let viewControllerProvider: @MainActor () -> UIViewController?
  private let lock = NSLock()
  private var pendingExterns: [String: PendingExtern] = [:]
  private var pendingStoreProducts: [String: PendingStoreProduct] = [:]
  private var pendingStoreHas: [String: PendingStoreHas] = [:]
  private var pendingStoreStatuses: [String: PendingStoreStatus] = [:]
  private var modalMetadata: [String: ModalMetadata] = [:]
  private var inFlightRefreshes: Set<String> = []

  @MainActor
  private var sessions: [String: ActiveSession] = [:]

  @MainActor
  private var inlineViews: [String: NuxViewController] = [:]

  @MainActor
  private var inlineContainers: [String: NuxPlatformContainerView] = [:]

  init(
    flutterApi: PNuxieFlutterApi,
    lookupAsset: @escaping (String, String?) -> String,
    viewControllerProvider: @escaping @MainActor () -> UIViewController? = { nil }
  ) {
    self.flutterApi = flutterApi
    self.lookupAsset = lookupAsset
    self.viewControllerProvider = viewControllerProvider
  }

  func preload(sourceJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
    Task {
      do {
        let sourceObj = try Self.decodeJSONObject(sourceJson, label: "source")
        let bundle = try self.parseBundle(sourceObj)
        _ = try await NuxLoader.shared.load(bundle)
        self.scheduleBackgroundRefreshIfNeeded(bundle)
        completion(.success(()))
      } catch {
        completion(.failure(Self.toPigeonError(error)))
      }
    }
  }

  private func scheduleBackgroundRefreshIfNeeded(_ bundle: NuxBundle) {
    guard case .remote(let url, _, .cacheFirstThenRefresh) = bundle else { return }
    let key = url.absoluteString
    let shouldStart = lock.withLock { () -> Bool in
      guard !inFlightRefreshes.contains(key) else { return false }
      inFlightRefreshes.insert(key)
      return true
    }
    guard shouldStart else { return }
    Task.detached(priority: .utility) { [weak self] in
      defer {
        _ = self?.lock.withLock { self?.inFlightRefreshes.remove(key) }
      }
      _ = try? await NuxLoader.shared.refresh(bundle)
    }
  }

  func present(startPayloadJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
    Task { @MainActor in
      do {
        let payload = try Self.decodeJSONObject(startPayloadJson, label: "startPayload")
        let parsed = try self.parseSessionStart(payload)
        guard let host = self.topMostViewController() else {
          throw PigeonError(
            code: "noHostViewController",
            message: "No active iOS view controller is available to present Nux.",
            details: nil
          )
        }
        let handle = NuxPresenter.present(
          parsed.bundle,
          from: host,
          configuration: parsed.configuration
        )
        self.scheduleBackgroundRefreshIfNeeded(parsed.bundle)
        if !parsed.outcomeFlag.finished {
          self.sessions[parsed.sessionId] = .modal(ModalSession(
            handle: handle,
            resources: parsed.initialResources,
            requestedDismissReason: nil
          ))
          self.lock.withLock {
            self.modalMetadata[parsed.sessionId] = ModalMetadata(
              colorScheme: parsed.colorScheme,
              registeredExternKeys: parsed.registeredExternKeys,
              useDefaultAppAdapter: parsed.useDefaultAppAdapter,
              storeMode: parsed.storeMode
            )
          }
        }
        completion(.success(()))
      } catch {
        completion(.failure(Self.toPigeonError(error)))
      }
    }
  }

  @MainActor
  func createPlatformView(frame: CGRect, arguments: Any?) -> FlutterPlatformView {
    guard let payloadJson = arguments as? String else {
      return EmptyNuxPlatformView(frame: frame)
    }
    do {
      let payload = try Self.decodeJSONObject(payloadJson, label: "creationParams")
      let parsed = try parseSessionStart(payload)
      let viewController = NuxViewController(
        bundle: parsed.bundle,
        configuration: parsed.configuration
      )
      scheduleBackgroundRefreshIfNeeded(parsed.bundle)
      inlineViews[parsed.sessionId] = viewController
      if !parsed.outcomeFlag.finished {
        sessions[parsed.sessionId] = .inline(InlineSession(
          viewController: viewController,
          resources: parsed.initialResources,
          storeMode: parsed.storeMode,
          storeDelegate: parsed.storeDelegate,
          requestedDismissReason: nil
        ))
      }
      let platformView = FlutterNuxPlatformView(
        frame: frame,
        sessionId: parsed.sessionId,
        viewController: viewController,
        onDispose: { [weak self] sessionId in
          Task { @MainActor [weak self] in
            self?.disposeView(sessionId: sessionId)
          }
        }
      )
      inlineContainers[parsed.sessionId] = platformView.container
      return platformView
    } catch {
      if let payload = try? Self.decodeJSONObject(payloadJson, label: "creationParams"),
         let sessionId = payload["sessionId"] as? String {
        let (code, message) = Self.errorCodeAndMessage(error)
        emitOutcome(
          sessionId: sessionId,
          event: PNuxOutcomeEvent(
            sessionId: sessionId,
            kind: "failed",
            reason: nil,
            errorCode: code,
            errorMessage: message
          )
        )
      }
      return EmptyNuxPlatformView(frame: frame)
    }
  }

  func updateResources(sessionId: String, resourcesJson: String) throws {
    let rawMap = try Self.decodeJSONObject(resourcesJson, label: "resources")
    let patch = try Self.parseValueMap(rawMap)
    Task { @MainActor [weak self] in
      guard let self, let session = self.sessions[sessionId] else { return }
      switch session {
      case .modal(var modal):
        for (key, value) in patch {
          modal.resources[key] = value
        }
        self.sessions[sessionId] = .modal(modal)
        modal.handle.updateResources(modal.resources)
      case .inline(var inline):
        for (key, value) in patch {
          inline.resources[key] = value
        }
        self.sessions[sessionId] = .inline(inline)
        inline.viewController.updateResources(inline.resources)
      }
    }
  }

  func setColorScheme(sessionId: String, colorScheme: String) throws {
    let mode = try Self.parseColorScheme(colorScheme)
    if let metadata = lock.withLock({ modalMetadata[sessionId] }) {
      if metadata.colorScheme != mode {
        throw PigeonError(
          code: "unsupportedOperation",
          message: "iOS modal Nux presentations do not support changing colorScheme after start; pass colorScheme in NuxConfiguration or use inline NuxView.",
          details: nil
        )
      }
      return
    }
    Task { @MainActor [weak self] in
      guard let session = self?.sessions[sessionId] else { return }
      if case .inline(let inline) = session {
        inline.viewController.updateColorScheme(mode)
      }
    }
  }

  func updateHandlers(
    sessionId: String,
    sendKeys: [PNuxExternKey?],
    sourceKeys: [PNuxExternKey?],
    useDefaultAppAdapter: Bool,
    storeMode: String
  ) throws {
    try Self.validateStoreMode(storeMode)
    let parsedSendKeys = sendKeys.compactMap { Self.parsePigeonExternKey($0) }
    let parsedSourceKeys = sourceKeys.compactMap { Self.parsePigeonExternKey($0) }
    let allKeys = Set(parsedSendKeys).union(parsedSourceKeys)
    if let metadata = lock.withLock({ modalMetadata[sessionId] }) {
      if metadata.registeredExternKeys != allKeys
        || metadata.useDefaultAppAdapter != useDefaultAppAdapter
        || metadata.storeMode != storeMode {
        throw PigeonError(
          code: "unsupportedOperation",
          message: "iOS modal Nux presentations do not support changing registered extern keys or host adapters after start; swap handler closures with the same keys or use inline NuxView.",
          details: nil
        )
      }
      return
    }
    let orderedKeys = Self.uniqueOrderedKeys(parsedSendKeys, parsedSourceKeys)
    let sendHandlers = makeExternHandlers(sessionId: sessionId, kind: "send", keys: orderedKeys)
    let sourceHandlers = makeExternHandlers(sessionId: sessionId, kind: "source", keys: orderedKeys)
    let appAdapter: (any NuxAppAdapter)? = useDefaultAppAdapter ? NuxDefaultAppAdapter() : nil

    Task { @MainActor [weak self] in
      guard let self, let session = self.sessions[sessionId] else { return }
      if case .inline(var inline) = session {
        let storeDelegate: (any NuxStoreDelegate)?
        if inline.storeMode == storeMode {
          storeDelegate = inline.storeDelegate
        } else {
          storeDelegate = try? self.makeStoreDelegate(sessionId: sessionId, storeMode: storeMode)
          inline.storeMode = storeMode
          inline.storeDelegate = storeDelegate
          self.sessions[sessionId] = .inline(inline)
        }
        inline.viewController.updateAdapters(
          sendHandlers: sendHandlers,
          sourceHandlers: sourceHandlers,
          app: appAdapter,
          store: storeDelegate
        )
      }
    }
  }

  func dismiss(sessionId: String, reason: String?, completion: @escaping (Result<Void, Error>) -> Void) {
    Task { @MainActor [weak self] in
      guard let self else {
        completion(.success(()))
        return
      }
      guard let session = self.sessions[sessionId] else {
        completion(.success(()))
        return
      }
      let normalizedReason = reason?.isEmpty == false ? reason : nil
      switch session {
      case .modal(var modal):
        modal.requestedDismissReason = normalizedReason
        self.sessions[sessionId] = .modal(modal)
        await modal.handle.dismiss()
      case .inline(var inline):
        inline.requestedDismissReason = normalizedReason
        self.sessions[sessionId] = .inline(inline)
        await inline.viewController.dismissExperience()
      }
      self.sessions.removeValue(forKey: sessionId)
      self.lock.withLock {
        _ = self.modalMetadata.removeValue(forKey: sessionId)
      }
      self.cancelPending(sessionId: sessionId, reason: normalizedReason ?? "dismissed")
      completion(.success(()))
    }
  }

  @MainActor
  func disposeView(sessionId: String) {
    sessions.removeValue(forKey: sessionId)
    lock.withLock {
      _ = modalMetadata.removeValue(forKey: sessionId)
    }
    if let container = inlineContainers.removeValue(forKey: sessionId) {
      container.markDisposed()
    }
    if let viewController = inlineViews.removeValue(forKey: sessionId) {
      Self.detachAndTeardown(viewController)
    }
    cancelPending(sessionId: sessionId, reason: "view_disposed")
  }

  func completeExternCall(requestId: String, result: PNuxExternResult) {
    let pending = lock.withLock { pendingExterns.removeValue(forKey: requestId) }
    pending?.continuation.resume(returning: Self.parseExternResult(result))
  }

  func completeStoreProduct(requestId: String, response: PNuxStoreProductResponse) {
    let pending = lock.withLock { pendingStoreProducts.removeValue(forKey: requestId) }
    pending?.continuation.resume(returning: Self.parseStoreProductResponse(response))
  }

  func completeStoreHas(requestId: String, response: PNuxStoreHasResponse) {
    let pending = lock.withLock { pendingStoreHas.removeValue(forKey: requestId) }
    pending?.continuation.resume(returning: Self.parseStoreHasResponse(response))
  }

  func completeStoreStatus(requestId: String, status: String) {
    let pending = lock.withLock { pendingStoreStatuses.removeValue(forKey: requestId) }
    pending?.continuation.resume(returning: Self.parseStorePurchaseStatus(status))
  }

  func cancelAll(reason: String) {
    let (externs, products, hasCalls, statuses) = lock.withLock {
      let snapshot = (
        Array(pendingExterns.values),
        Array(pendingStoreProducts.values),
        Array(pendingStoreHas.values),
        Array(pendingStoreStatuses.values)
      )
      pendingExterns.removeAll()
      pendingStoreProducts.removeAll()
      pendingStoreHas.removeAll()
      pendingStoreStatuses.removeAll()
      modalMetadata.removeAll()
      return snapshot
    }
    externs.forEach {
      $0.continuation.resume(returning: .failure(code: .refused, reason: reason, message: "Flutter bridge detached."))
    }
    products.forEach {
      $0.continuation.resume(returning: .failure(NuxStoreError.other(reason)))
    }
    hasCalls.forEach {
      $0.continuation.resume(returning: .failure(NuxStoreError.other(reason)))
    }
    statuses.forEach {
      $0.continuation.resume(returning: .failed)
    }
    // Capture `self` strongly so detach cleanup still executes when triggered from plugin `deinit`.
    Task { @MainActor in
      let activeSessions = self.sessions
      let activeInlineViews = self.inlineViews
      let activeContainers = self.inlineContainers
      self.sessions.removeAll()
      self.inlineViews.removeAll()
      self.inlineContainers.removeAll()
      for container in activeContainers.values {
        container.markDisposed()
      }
      for viewController in activeInlineViews.values {
        Self.detachAndTeardown(viewController)
      }
      for session in activeSessions.values {
        if case .modal(let modal) = session {
          await modal.handle.dismiss()
        }
      }
    }
  }

  @MainActor
  private static func detachAndTeardown(_ viewController: NuxViewController) {
    if viewController.parent != nil {
      viewController.willMove(toParent: nil)
      viewController.viewIfLoaded?.removeFromSuperview()
      viewController.removeFromParent()
    } else {
      viewController.viewIfLoaded?.removeFromSuperview()
    }
    viewController.teardown()
  }

  private func cancelPending(sessionId: String, reason: String) {
    let (externs, products, hasCalls, statuses) = lock.withLock {
      var matchedExterns: [PendingExtern] = []
      for (key, value) in pendingExterns where value.sessionId == sessionId {
        matchedExterns.append(value)
        pendingExterns.removeValue(forKey: key)
      }
      var matchedProducts: [PendingStoreProduct] = []
      for (key, value) in pendingStoreProducts where value.sessionId == sessionId {
        matchedProducts.append(value)
        pendingStoreProducts.removeValue(forKey: key)
      }
      var matchedHas: [PendingStoreHas] = []
      for (key, value) in pendingStoreHas where value.sessionId == sessionId {
        matchedHas.append(value)
        pendingStoreHas.removeValue(forKey: key)
      }
      var matchedStatuses: [PendingStoreStatus] = []
      for (key, value) in pendingStoreStatuses where value.sessionId == sessionId {
        matchedStatuses.append(value)
        pendingStoreStatuses.removeValue(forKey: key)
      }
      return (matchedExterns, matchedProducts, matchedHas, matchedStatuses)
    }
    externs.forEach {
      $0.continuation.resume(returning: .failure(code: .refused, reason: reason, message: "Standalone Nux session ended."))
    }
    products.forEach {
      $0.continuation.resume(returning: .failure(NuxStoreError.other(reason)))
    }
    hasCalls.forEach {
      $0.continuation.resume(returning: .failure(NuxStoreError.other(reason)))
    }
    statuses.forEach {
      $0.continuation.resume(returning: .failed)
    }
  }

  // MARK: - Extern & Store Dispatch

  private func invokeExtern(
    sessionId: String,
    kind: String,
    key: NuxExternKey,
    arguments: [String: NuxValue]
  ) async -> NuxExternResult {
    let requestId = UUID().uuidString
    let argumentsJson = Self.encodeValueMapJSON(arguments)
    let request = PNuxExternCallRequest(
      requestId: requestId,
      sessionId: sessionId,
      kind: kind,
      library: key.library,
      name: key.name,
      awaited: kind == "source",
      argumentsJson: argumentsJson
    )
    return await withCheckedContinuation { continuation in
      lock.withLock {
        pendingExterns[requestId] = PendingExtern(sessionId: sessionId, continuation: continuation)
      }
      Task { @MainActor [weak self] in
        self?.flutterApi.onNuxExternCall(request: request) { _ in }
      }
      Task { [weak self] in
        try? await Task.sleep(nanoseconds: 30_000_000_000)
        guard let self else { return }
        let expired = self.lock.withLock { self.pendingExterns.removeValue(forKey: requestId) }
        expired?.continuation.resume(returning: .failure(
          code: .timeout,
          reason: "extern_timeout",
          message: "Flutter handler for \(key.displayName) timed out."
        ))
      }
    }
  }

  fileprivate func requestStoreProduct(sessionId: String, productId: String) async throws -> NuxStoreProduct? {
    let requestId = UUID().uuidString
    let request = PNuxStoreRequest(
      requestId: requestId,
      sessionId: sessionId,
      operation: "product",
      productId: productId
    )
    let result: Result<NuxStoreProduct?, Error> = await withCheckedContinuation { continuation in
      lock.withLock {
        pendingStoreProducts[requestId] = PendingStoreProduct(sessionId: sessionId, continuation: continuation)
      }
      Task { @MainActor [weak self] in
        self?.flutterApi.onNuxStoreRequest(request: request) { _ in }
      }
      Task { [weak self] in
        try? await Task.sleep(nanoseconds: 30_000_000_000)
        guard let self else { return }
        let expired = self.lock.withLock { self.pendingStoreProducts.removeValue(forKey: requestId) }
        expired?.continuation.resume(returning: .failure(NuxStoreError.timeout))
      }
    }
    return try result.get()
  }

  fileprivate func requestStoreHas(sessionId: String, productId: String) async throws -> Bool {
    let requestId = UUID().uuidString
    let request = PNuxStoreRequest(
      requestId: requestId,
      sessionId: sessionId,
      operation: "has",
      productId: productId
    )
    let result: Result<Bool, Error> = await withCheckedContinuation { continuation in
      lock.withLock {
        pendingStoreHas[requestId] = PendingStoreHas(sessionId: sessionId, continuation: continuation)
      }
      Task { @MainActor [weak self] in
        self?.flutterApi.onNuxStoreRequest(request: request) { _ in }
      }
      Task { [weak self] in
        try? await Task.sleep(nanoseconds: 30_000_000_000)
        guard let self else { return }
        let expired = self.lock.withLock { self.pendingStoreHas.removeValue(forKey: requestId) }
        expired?.continuation.resume(returning: .failure(NuxStoreError.timeout))
      }
    }
    return try result.get()
  }

  fileprivate func requestStoreStatus(
    sessionId: String,
    operation: String,
    productId: String?
  ) async -> NuxStorePurchaseStatus {
    let requestId = UUID().uuidString
    let request = PNuxStoreRequest(
      requestId: requestId,
      sessionId: sessionId,
      operation: operation,
      productId: productId
    )
    return await withCheckedContinuation { continuation in
      lock.withLock {
        pendingStoreStatuses[requestId] = PendingStoreStatus(sessionId: sessionId, continuation: continuation)
      }
      Task { @MainActor [weak self] in
        self?.flutterApi.onNuxStoreRequest(request: request) { _ in }
      }
      Task { [weak self] in
        try? await Task.sleep(nanoseconds: 120_000_000_000)
        guard let self else { return }
        let expired = self.lock.withLock { self.pendingStoreStatuses.removeValue(forKey: requestId) }
        expired?.continuation.resume(returning: .failed)
      }
    }
  }

  // MARK: - Wire Decoding & Configuration Construction

  private struct ParsedSessionStart {
    let sessionId: String
    let bundle: NuxBundle
    let configuration: NuxConfiguration
    let initialResources: [String: NuxValue]
    let colorScheme: NuxColorSchemeMode
    let registeredExternKeys: Set<NuxExternKey>
    let useDefaultAppAdapter: Bool
    let storeMode: String
    let storeDelegate: (any NuxStoreDelegate)?
    let outcomeFlag: OutcomeFlag
  }

  private func parseSessionStart(_ payload: [String: Any]) throws -> ParsedSessionStart {
    guard let sessionId = payload["sessionId"] as? String, !sessionId.isEmpty else {
      throw PigeonError(code: "invalidConfiguration", message: "Missing standalone sessionId.", details: nil)
    }
    guard let sourceObj = payload["source"] as? [String: Any] else {
      throw PigeonError(code: "invalidConfiguration", message: "Missing standalone source.", details: nil)
    }
    let bundle = try parseBundle(sourceObj)
    let resources = try (payload["resources"] as? [String: Any]).map(Self.parseValueMap) ?? [:]
    let startEvent = payload["startEvent"] as? String
    let startArguments = try (payload["startArguments"] as? [String: Any]).map(Self.parseValueMap) ?? [:]
    let presentationMode = try Self.parsePresentationMode(payload["presentationMode"] as? String ?? "automatic")
    let colorScheme = try Self.parseColorScheme(payload["colorScheme"] as? String ?? "system")
    let persistenceURL = (payload["persistencePath"] as? String).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
    let useDefaultAppAdapter = (payload["useDefaultAppAdapter"] as? Bool) ?? true
    let storeMode = (payload["storeMode"] as? String) ?? "default"
    let sendKeys = try Self.parseWireExternKeys(payload["sendKeys"] as? [[String: Any]] ?? [])
    let sourceKeys = try Self.parseWireExternKeys(payload["sourceKeys"] as? [[String: Any]] ?? [])
    let orderedKeys = Self.uniqueOrderedKeys(sendKeys, sourceKeys)

    // Register the union of keys in both maps so native router fallback never flips call-site `awaited` polarity.
    let sendHandlers = makeExternHandlers(sessionId: sessionId, kind: "send", keys: orderedKeys)
    let sourceHandlers = makeExternHandlers(sessionId: sessionId, kind: "source", keys: orderedKeys)
    let appAdapter: (any NuxAppAdapter)? = useDefaultAppAdapter ? NuxDefaultAppAdapter() : nil
    let storeDelegate = try makeStoreDelegate(sessionId: sessionId, storeMode: storeMode)
    let outcomeFlag = OutcomeFlag()

    let configuration = NuxConfiguration(
      resources: resources,
      startEvent: startEvent,
      startArguments: startArguments,
      presentationMode: presentationMode,
      colorScheme: colorScheme,
      persistenceURL: persistenceURL,
      loader: NuxLoader.shared,
      app: appAdapter,
      store: storeDelegate,
      sendHandlers: sendHandlers,
      sourceHandlers: sourceHandlers,
      onOutcome: { [weak self] outcome in
        outcomeFlag.finished = true
        guard let self else { return }
        let removedSession = self.sessions.removeValue(forKey: sessionId)
        self.lock.withLock {
          _ = self.modalMetadata.removeValue(forKey: sessionId)
        }
        let requestedReason: String? = switch removedSession {
        case .modal(let modal): modal.requestedDismissReason
        case .inline(let inline): inline.requestedDismissReason
        case nil: nil
        }
        self.cancelPending(sessionId: sessionId, reason: "session_ended")
        self.emitOutcome(
          sessionId: sessionId,
          event: Self.encodeOutcome(
            sessionId: sessionId,
            outcome: outcome,
            fallbackDismissReason: requestedReason
          )
        )
      }
    )

    return ParsedSessionStart(
      sessionId: sessionId,
      bundle: bundle,
      configuration: configuration,
      initialResources: resources,
      colorScheme: colorScheme,
      registeredExternKeys: Set(orderedKeys),
      useDefaultAppAdapter: useDefaultAppAdapter,
      storeMode: storeMode,
      storeDelegate: storeDelegate,
      outcomeFlag: outcomeFlag
    )
  }

  private static func uniqueOrderedKeys(_ first: [NuxExternKey], _ second: [NuxExternKey]) -> [NuxExternKey] {
    var seen: Set<NuxExternKey> = []
    var ordered: [NuxExternKey] = []
    ordered.reserveCapacity(first.count + second.count)
    for key in first where seen.insert(key).inserted {
      ordered.append(key)
    }
    for key in second where seen.insert(key).inserted {
      ordered.append(key)
    }
    return ordered
  }

  private static func validateStoreMode(_ storeMode: String) throws {
    switch storeMode {
    case "default", "disabled", "custom":
      return
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unknown storeMode '\(storeMode)'.", details: nil)
    }
  }

  private func makeExternHandlers(
    sessionId: String,
    kind: String,
    keys: [NuxExternKey]
  ) -> [NuxExternKey: NuxExternHandler] {
    var handlers: [NuxExternKey: NuxExternHandler] = [:]
    handlers.reserveCapacity(keys.count)
    for key in keys {
      handlers[key] = { [weak self] arguments in
        guard let self else {
          return .failure(code: .refused, reason: "bridge_detached", message: "Flutter bridge detached.")
        }
        return await self.invokeExtern(
          sessionId: sessionId,
          kind: kind,
          key: key,
          arguments: arguments
        )
      }
    }
    return handlers
  }

  private func makeStoreDelegate(sessionId: String, storeMode: String) throws -> (any NuxStoreDelegate)? {
    switch storeMode {
    case "default":
      return NuxStoreKitAdapter()
    case "disabled":
      return nil
    case "custom":
      return FlutterNuxStoreDelegate(sessionId: sessionId, bridge: self)
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unknown storeMode '\(storeMode)'.", details: nil)
    }
  }

  @MainActor
  private func emitOutcome(sessionId: String, event: PNuxOutcomeEvent) {
    flutterApi.onNuxOutcome(event: event) { _ in }
  }

  private func parseBundle(_ object: [String: Any]) throws -> NuxBundle {
    guard let kind = object["kind"] as? String else {
      throw PigeonError(code: "invalidConfiguration", message: "Missing NuxSource kind.", details: nil)
    }
    switch kind {
    case "app_bundle":
      guard let name = object["name"] as? String, !name.isEmpty else {
        throw PigeonError(code: "invalidConfiguration", message: "Missing app_bundle name.", details: nil)
      }
      return .appBundle(named: name, in: .main)
    case "flutter_asset":
      guard let assetKey = object["assetKey"] as? String, !assetKey.isEmpty else {
        throw PigeonError(code: "invalidConfiguration", message: "Missing flutter_asset assetKey.", details: nil)
      }
      let package = object["package"] as? String
      let resolved = lookupAsset(assetKey, package)
      return .appBundle(named: resolved, bundleURL: Bundle.main.bundleURL)
    case "directory":
      guard let path = object["path"] as? String, !path.isEmpty else {
        throw PigeonError(code: "invalidConfiguration", message: "Missing directory path.", details: nil)
      }
      let trust = try Self.parseTrustPolicy(object["trust"] as? [String: Any])
      return .localDirectory(url: URL(fileURLWithPath: path), trust: trust)
    case "archive":
      guard let path = object["path"] as? String, !path.isEmpty else {
        throw PigeonError(code: "invalidConfiguration", message: "Missing archive path.", details: nil)
      }
      let trust = try Self.parseTrustPolicy(object["trust"] as? [String: Any])
      return .archive(url: URL(fileURLWithPath: path), trust: trust)
    case "remote":
      guard let urlString = object["url"] as? String, let url = URL(string: urlString) else {
        throw PigeonError(code: "invalidURL", message: "Invalid remote NuxSource URL.", details: nil)
      }
      let trustObj = object["trust"] as? [String: Any]
      if trustObj?["kind"] as? String == "development",
         (trustObj?["allowLoopbackHttp"] as? Bool) == false,
         url.scheme?.lowercased() == "http" {
        throw PigeonError(
          code: "invalidURL",
          message: "Loopback HTTP is disabled by NuxTrustPolicy.development(allowLoopbackHttp: false).",
          details: nil
        )
      }
      let trust = try Self.parseTrustPolicy(trustObj)
      let cache = try Self.parseCachePolicy(object["cachePolicy"] as? String ?? "cache_first_then_refresh")
      return .remote(url: url, trust: trust, cache: cache)
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unsupported NuxSource kind '\(kind)'.", details: nil)
    }
  }

  private static func parseTrustPolicy(_ object: [String: Any]?) throws -> NuxTrustPolicy {
    guard let object, let kind = object["kind"] as? String else {
      throw PigeonError(code: "invalidTrustPolicy", message: "Missing NuxTrustPolicy kind.", details: nil)
    }
    switch kind {
    case "app_bundle":
      return .appBundle
    case "development":
      return .development
    case "unsigned_remote_unsafe":
      return .unsignedRemoteUnsafe(allowHostExterns: false)
    case "signed":
      guard let keyEntries = object["publicKeys"] as? [[String: Any]], !keyEntries.isEmpty else {
        throw PigeonError(code: "invalidTrustPolicy", message: "Signed policy requires publicKeys.", details: nil)
      }
      let publicKeys = try keyEntries.map { entry -> NuxPublicKey in
        guard let keyText = entry["key"] as? String else {
          throw PigeonError(code: "invalidPublicKey", message: "Missing public key text.", details: nil)
        }
        return try NuxPublicKey(id: entry["id"] as? String, nuxpub: keyText)
      }
      guard let bundleId = object["bundleId"] as? String, !bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw PigeonError(code: "invalidTrustPolicy", message: "Signed policy requires a non-empty bundleId.", details: nil)
      }
      let minimumVersion: UInt64?
      if let rawMin = object["minimumVersion"] as? NSNumber {
        let intVal = rawMin.int64Value
        guard intVal >= 1 else {
          throw PigeonError(code: "invalidTrustPolicy", message: "minimumVersion must be >= 1.", details: nil)
        }
        minimumVersion = UInt64(intVal)
      } else {
        minimumVersion = nil
      }
      let enforceExpiration = (object["enforceExpiration"] as? Bool) ?? true
      let clockSkewMs = (object["clockSkewToleranceMs"] as? NSNumber)?.doubleValue ?? 300_000.0
      let enforceMonotonic = (object["enforceMonotonicVersion"] as? Bool) ?? false
      let antiRollback: NuxAntiRollbackConfiguration?
      if enforceMonotonic {
        let storageURL = (object["watermarkStoragePath"] as? String).flatMap {
          $0.isEmpty ? nil : URL(fileURLWithPath: $0)
        }
        antiRollback = NuxAntiRollbackConfiguration(
          trustDomain: object["antiRollbackTrustDomain"] as? String,
          storageURL: storageURL
        )
      } else {
        antiRollback = nil
      }
      return .signed(
        publicKeys: publicKeys,
        bundleId: bundleId,
        minimumVersion: minimumVersion,
        enforceExpiration: enforceExpiration,
        clockSkewTolerance: clockSkewMs / 1000.0,
        antiRollback: antiRollback
      )
    default:
      throw PigeonError(code: "invalidTrustPolicy", message: "Unknown NuxTrustPolicy kind '\(kind)'.", details: nil)
    }
  }

  private static func parseCachePolicy(_ value: String) throws -> NuxCachePolicy {
    switch value {
    case "cache_first_then_refresh": return .cacheFirstThenRefresh
    case "network_first_with_fallback": return .networkFirstWithFallback
    case "cache_only": return .cacheOnly
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unknown NuxCachePolicy '\(value)'.", details: nil)
    }
  }

  private static func parsePresentationMode(_ value: String) throws -> NuxPresentationMode {
    switch value {
    case "automatic": return .automatic
    case "inline_only": return .inlineOnly
    case "native_modals": return .nativeModals
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unknown NuxPresentationMode '\(value)'.", details: nil)
    }
  }

  private static func parseColorScheme(_ value: String) throws -> NuxColorSchemeMode {
    switch value {
    case "system": return .system
    case "light": return .light
    case "dark": return .dark
    default:
      throw PigeonError(code: "invalidConfiguration", message: "Unknown NuxColorSchemeMode '\(value)'.", details: nil)
    }
  }

  private static func parseWireExternKeys(_ raw: [[String: Any]]) throws -> [NuxExternKey] {
    try raw.map { entry in
      guard let name = entry["name"] as? String, !name.isEmpty else {
        throw PigeonError(code: "invalidConfiguration", message: "Extern key requires a non-empty name.", details: nil)
      }
      return NuxExternKey(library: entry["library"] as? String, name: name)
    }
  }

  private static func parsePigeonExternKey(_ key: PNuxExternKey?) -> NuxExternKey? {
    guard let key, let name = key.name, !name.isEmpty else { return nil }
    return NuxExternKey(library: key.library, name: name)
  }

  private static func decodeJSONObject(_ text: String, label: String) throws -> [String: Any] {
    guard let data = text.data(using: .utf8),
          let decoded = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
      throw PigeonError(code: "invalidValue", message: "Expected JSON object for \(label).", details: nil)
    }
    return decoded
  }

  private static func parseValueMap(_ raw: [String: Any]) throws -> [String: NuxValue] {
    var result: [String: NuxValue] = [:]
    result.reserveCapacity(raw.count)
    for (key, value) in raw {
      result[key] = try parseValue(value, depth: 0)
    }
    return result
  }

  private static func parseValue(_ raw: Any, depth: Int) throws -> NuxValue {
    guard depth <= 64 else {
      throw PigeonError(code: "invalidValue", message: "NuxValue exceeds maximum nesting depth.", details: nil)
    }
    guard let object = raw as? [String: Any], let tag = object["t"] as? String else {
      throw PigeonError(code: "invalidValue", message: "Malformed tagged NuxValue payload.", details: nil)
    }
    switch tag {
    case "null":
      return .null
    case "bool":
      guard let num = object["v"] as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() else {
        throw PigeonError(code: "invalidValue", message: "Expected bool in tagged NuxValue.", details: nil)
      }
      return .bool(num.boolValue)
    case "number":
      guard let num = object["v"] as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else {
        throw PigeonError(code: "invalidValue", message: "Expected number in tagged NuxValue.", details: nil)
      }
      let value = num.doubleValue
      guard value.isFinite else {
        throw PigeonError(code: "invalidValue", message: "Non-finite number in tagged NuxValue.", details: nil)
      }
      return .number(value)
    case "string":
      guard let text = object["v"] as? String else {
        throw PigeonError(code: "invalidValue", message: "Expected string in tagged NuxValue.", details: nil)
      }
      return .string(text)
    case "duration_ms":
      guard let num = object["v"] as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else {
        throw PigeonError(code: "invalidValue", message: "Expected integer milliseconds for duration_ms.", details: nil)
      }
      return .durationMilliseconds(num.int64Value)
    case "moment_ms":
      guard let num = object["v"] as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else {
        throw PigeonError(code: "invalidValue", message: "Expected integer milliseconds for moment_ms.", details: nil)
      }
      return .momentMilliseconds(num.int64Value)
    case "list":
      guard let items = object["v"] as? [Any] else {
        throw PigeonError(code: "invalidValue", message: "Expected array in tagged NuxValue list.", details: nil)
      }
      return .list(try items.map { try parseValue($0, depth: depth + 1) })
    case "record":
      guard let fields = object["v"] as? [String: Any] else {
        throw PigeonError(code: "invalidValue", message: "Expected object in tagged NuxValue record.", details: nil)
      }
      var mapped: [String: NuxValue] = [:]
      mapped.reserveCapacity(fields.count)
      for (key, value) in fields {
        mapped[key] = try parseValue(value, depth: depth + 1)
      }
      return .record(mapped)
    default:
      throw PigeonError(code: "invalidValue", message: "Unknown tagged NuxValue tag '\(tag)'.", details: nil)
    }
  }

  private static func encodeValue(_ value: NuxValue) -> [String: Any] {
    switch value {
    case .null:
      return ["t": "null"]
    case .bool(let flag):
      return ["t": "bool", "v": flag]
    case .number(let num):
      return ["t": "number", "v": num.isFinite ? num : 0.0]
    case .string(let text):
      return ["t": "string", "v": text]
    case .durationMilliseconds(let ms):
      return ["t": "duration_ms", "v": ms]
    case .momentMilliseconds(let ms):
      return ["t": "moment_ms", "v": ms]
    case .list(let items):
      return ["t": "list", "v": items.map(encodeValue)]
    case .record(let fields):
      return ["t": "record", "v": fields.mapValues(encodeValue)]
    }
  }

  private static func encodeValueMapJSON(_ values: [String: NuxValue]) -> String {
    let payload = values.mapValues(encodeValue)
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
          let text = String(data: data, encoding: .utf8) else {
      return "{}"
    }
    return text
  }

  private static func parseExternResult(_ result: PNuxExternResult) -> NuxExternResult {
    switch result.kind {
    case "ok":
      guard let valueJson = result.valueJson, !valueJson.isEmpty else {
        return .ok(nil)
      }
      do {
        let obj = try decodeJSONObject(valueJson, label: "externResult.value")
        return .ok(try parseValue(obj, depth: 0))
      } catch {
        return .failure(code: .shape, reason: "invalid_extern_value", message: error.localizedDescription)
      }
    case "fields":
      guard let fieldsJson = result.fieldsJson,
            let data = fieldsJson.data(using: .utf8),
            let items = try? JSONSerialization.jsonObject(with: data, options: []) as? [Any] else {
        return .failure(code: .shape, reason: "invalid_extern_fields", message: "Malformed fields payload.")
      }
      do {
        return .fields(try items.map { try parseValue($0, depth: 0) })
      } catch {
        return .failure(code: .shape, reason: "invalid_extern_fields", message: error.localizedDescription)
      }
    default:
      let code = result.failureCode.flatMap(NuxFailureCode.init(rawValue:)) ?? .error
      return .failure(
        code: code,
        reason: result.reason ?? "extern_failed",
        message: result.message ?? "Flutter extern handler failed."
      )
    }
  }

  private static func parseStoreProductResponse(
    _ response: PNuxStoreProductResponse
  ) -> Result<NuxStoreProduct?, Error> {
    if let errorCode = response.errorCode {
      return .failure(parseStoreError(code: errorCode, message: response.errorMessage))
    }
    guard response.found == true, let product = response.product,
          let id = product.id, let title = product.title, let price = product.price else {
      return .success(nil)
    }
    let offer: NuxStoreOffer? = product.offer.flatMap { raw in
      guard let kind = raw.kind.flatMap(NuxStoreOfferKind.init(rawValue:)) else { return nil }
      return NuxStoreOffer(
        kind: kind,
        price: raw.price,
        period: raw.period,
        units: raw.units,
        periods: raw.periods,
        eligible: raw.eligible ?? true
      )
    }
    return .success(NuxStoreProduct(
      id: id,
      title: title,
      price: price,
      period: product.period ?? "",
      perMonth: product.perMonth,
      owned: product.owned ?? false,
      offer: offer
    ))
  }

  private static func parseStoreHasResponse(
    _ response: PNuxStoreHasResponse
  ) -> Result<Bool, Error> {
    if let errorCode = response.errorCode {
      return .failure(parseStoreError(code: errorCode, message: response.errorMessage))
    }
    return .success(response.owned ?? false)
  }

  private static func parseStoreError(code: String, message: String?) -> NuxStoreError {
    switch code {
    case "offline": return .offline
    case "timeout": return .timeout
    default: return .other(message ?? "Store lookup failed.")
    }
  }

  private static func parseStorePurchaseStatus(_ raw: String) -> NuxStorePurchaseStatus {
    NuxStorePurchaseStatus(rawValue: raw) ?? .failed
  }

  private static func encodeOutcome(
    sessionId: String,
    outcome: NuxOutcome,
    fallbackDismissReason: String? = nil
  ) -> PNuxOutcomeEvent {
    switch outcome {
    case .exited:
      return PNuxOutcomeEvent(sessionId: sessionId, kind: "exited")
    case .dismissed(let reason):
      return PNuxOutcomeEvent(sessionId: sessionId, kind: "dismissed", reason: reason ?? fallbackDismissReason)
    case .failed(let error):
      let (code, message) = errorCodeAndMessage(error)
      return PNuxOutcomeEvent(
        sessionId: sessionId,
        kind: "failed",
        reason: nil,
        errorCode: code,
        errorMessage: message
      )
    }
  }

  private static func toPigeonError(_ error: Error) -> PigeonError {
    if let pigeon = error as? PigeonError { return pigeon }
    let (code, message) = errorCodeAndMessage(error)
    return PigeonError(code: code, message: message, details: nil)
  }

  private static func errorCodeAndMessage(_ error: Error) -> (String, String) {
    if let pigeon = error as? PigeonError {
      return (pigeon.code, pigeon.message ?? "Standalone Nux error.")
    }
    if let nuxError = error as? NuxError {
      let code: String = switch nuxError {
      case .invalidPublicKey: "invalidPublicKey"
      case .invalidTrustPolicy: "invalidTrustPolicy"
      case .bundleNotFound: "bundleNotFound"
      case .outsideAppBundle: "outsideAppBundle"
      case .symlinkRejected: "symlinkRejected"
      case .invalidURL: "invalidURL"
      case .redirectBlocked: "redirectBlocked"
      case .offline: "offline"
      case .networkError: "networkError"
      case .httpStatus: "httpStatus"
      case .missingSignature: "missingSignature"
      case .invalidSignature: "invalidSignature"
      case .invalidManifest: "invalidManifest"
      case .unsupportedPlanFormat: "unsupportedPlanFormat"
      case .unsupportedEngineApi: "unsupportedEngineApi"
      case .bundleIdMismatch: "bundleIdMismatch"
      case .versionTooLow: "versionTooLow"
      case .rollbackRejected: "rollbackRejected"
      case .expired: "expired"
      case .invalidArchive: "invalidArchive"
      case .limitExceeded: "limitExceeded"
      case .integrityMismatch: "integrityMismatch"
      case .invalidShaderAsset: "invalidShaderAsset"
      case .untrustedFeature: "untrustedFeature"
      case .cacheCorrupt: "cacheCorrupt"
      case .cacheMiss: "cacheMiss"
      case .invalidValue: "invalidValue"
      case .ioError: "ioError"
      case .startFailed: "startFailed"
      case .machineFault(let faultCode, _): faultCode
      case .unsupportedPlatform: "unsupportedPlatform"
      }
      return (code, nuxError.errorDescription ?? String(describing: nuxError))
    }
    return ("nuxError", error.localizedDescription)
  }

  @MainActor
  private func topMostViewController() -> UIViewController? {
    let base: UIViewController?
    if let registrarVC = viewControllerProvider() {
      base = registrarVC
    } else {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      let activeScene = scenes.first { $0.activationState == .foregroundActive }
        ?? scenes.first { $0.activationState == .foregroundInactive }
        ?? scenes.first
      base = activeScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        ?? activeScene?.windows.first?.rootViewController
    }
    var current = base
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }
}

private final class FlutterNuxStoreDelegate: NuxStoreDelegate, @unchecked Sendable {
  private let sessionId: String
  private weak var bridge: FlutterNuxStandaloneBridge?

  init(sessionId: String, bridge: FlutterNuxStandaloneBridge) {
    self.sessionId = sessionId
    self.bridge = bridge
  }

  func product(id: String) async throws -> NuxStoreProduct? {
    guard let bridge else { throw NuxStoreError.other("Flutter bridge detached.") }
    return try await bridge.requestStoreProduct(sessionId: sessionId, productId: id)
  }

  func has(id: String) async throws -> Bool {
    guard let bridge else { throw NuxStoreError.other("Flutter bridge detached.") }
    return try await bridge.requestStoreHas(sessionId: sessionId, productId: id)
  }

  func purchase(productId: String) async -> NuxStorePurchaseStatus {
    guard let bridge else { return .failed }
    return await bridge.requestStoreStatus(sessionId: sessionId, operation: "purchase", productId: productId)
  }

  func restore() async -> NuxStorePurchaseStatus {
    guard let bridge else { return .failed }
    return await bridge.requestStoreStatus(sessionId: sessionId, operation: "restore", productId: nil)
  }
}

final class FlutterNuxPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private weak var bridge: FlutterNuxStandaloneBridge?

  init(bridge: FlutterNuxStandaloneBridge) {
    self.bridge = bridge
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    guard let bridge else {
      return EmptyNuxPlatformView(frame: frame)
    }
    return MainActor.assumeIsolated {
      bridge.createPlatformView(frame: frame, arguments: args)
    }
  }
}

private final class EmptyNuxPlatformView: NSObject, FlutterPlatformView {
  private let container: UIView

  init(frame: CGRect) {
    self.container = UIView(frame: frame)
    self.container.backgroundColor = .clear
    super.init()
  }

  func view() -> UIView { container }
}

private final class NuxPlatformContainerView: UIView {
  private weak var childViewController: NuxViewController?
  private var isDisposed = false

  init(frame: CGRect, childViewController: NuxViewController) {
    self.childViewController = childViewController
    super.init(frame: frame)
    backgroundColor = .clear
    let childView = childViewController.view!
    childView.frame = bounds
    childView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(childView)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func markDisposed() {
    isDisposed = true
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard !isDisposed, window != nil, let child = childViewController, child.parent == nil,
          let host = nearestViewController() else { return }
    host.addChild(child)
    child.didMove(toParent: host)
  }

  private func nearestViewController() -> UIViewController? {
    var responder: UIResponder? = next
    while let current = responder {
      if let viewController = current as? UIViewController {
        return viewController
      }
      responder = current.next
    }
    return window?.rootViewController
  }
}

private final class FlutterNuxPlatformView: NSObject, FlutterPlatformView {
  private let sessionId: String
  private let viewController: NuxViewController
  fileprivate let container: NuxPlatformContainerView
  private let onDispose: (String) -> Void

  @MainActor
  init(
    frame: CGRect,
    sessionId: String,
    viewController: NuxViewController,
    onDispose: @escaping (String) -> Void
  ) {
    self.sessionId = sessionId
    self.viewController = viewController
    self.container = NuxPlatformContainerView(frame: frame, childViewController: viewController)
    self.onDispose = onDispose
    super.init()
  }

  deinit {
    onDispose(sessionId)
  }

  func view() -> UIView { container }
}
#endif
