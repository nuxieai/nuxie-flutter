import Foundation

#if os(iOS)
import Flutter
import UIKit
#endif

#if os(iOS) && canImport(Nux)
import Nux

private struct UncheckedSendableBox<Value>: @unchecked Sendable {
  let value: Value
}

/// Thin Pigeon and `FlutterPlatformView` adapter delegating standalone Nux
/// lifecycle, wire decoding, and async extern/store correlation to
/// `Nux.NuxStandaloneBridgeCore`.
final class FlutterNuxStandaloneBridge: @unchecked Sendable {
  private let flutterApi: PNuxieFlutterApi
  private let core: NuxStandaloneBridgeCore

  init(
    flutterApi: PNuxieFlutterApi,
    lookupAsset: @escaping (String, String?) -> String,
    viewControllerProvider: @escaping @MainActor () -> UIViewController? = { nil }
  ) {
    self.flutterApi = flutterApi
    let assetBox = UncheckedSendableBox(value: lookupAsset)
    let vcBox = UncheckedSendableBox(value: viewControllerProvider)
    let options = NuxStandaloneBridgeOptions(
      bridgeLabel: "Flutter",
      flutterAssetResolver: { assetKey, package in
        assetBox.value(assetKey, package)
      },
      emitIntrinsicSizeEvents: true,
      modalHostProvider: { @MainActor in
        let base = vcBox.value()
        guard let host = NuxStandaloneBridgeCore.topMostViewController(base: base) else {
          throw NuxBridgeFailure(
            code: "noHostViewController",
            message: "No active iOS view controller is available to present Nux."
          )
        }
        return NuxBridgeModalPresentationHost(viewController: host)
      }
    )
    self.core = NuxStandaloneBridgeCore(options: options)
    self.core.setEventSink { [weak self] event in
      self?.dispatchEvent(event) ?? false
    }
  }

  func preload(sourceJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
    Task {
      do {
        try await core.preload(sourceJson: sourceJson)
        completion(.success(()))
      } catch {
        completion(.failure(Self.toPigeonError(error)))
      }
    }
  }

  func present(startPayloadJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
    Task { @MainActor in
      do {
        try core.present(startPayloadJson: startPayloadJson)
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
    let container = UIView(frame: frame)
    container.backgroundColor = .clear
    do {
      let sessionId = try core.mountInlineView(payloadJson: payloadJson, in: container)
      return FlutterNuxPlatformView(
        sessionId: sessionId,
        container: container,
        onDispose: { [weak self] disposedSessionId in
          Task { @MainActor [weak self] in
            self?.disposeView(sessionId: disposedSessionId)
          }
        }
      )
    } catch {
      if let payload = try? NuxBridgeWire.parseJSONObject(payloadJson, label: "creationParams"),
         let sessionId = payload["sessionId"] as? String, !sessionId.isEmpty {
        let (code, message) = NuxBridgeWire.errorCodeAndMessage(error)
        flutterApi.onNuxOutcome(
          event: PNuxOutcomeEvent(
            sessionId: sessionId,
            kind: "failed",
            reason: nil,
            errorCode: code,
            errorMessage: message
          )
        ) { _ in }
      }
      return EmptyNuxPlatformView(frame: frame)
    }
  }

  func updateResources(sessionId: String, resourcesJson: String) throws {
    do {
      try core.updateResources(sessionId: sessionId, resourcesJson: resourcesJson)
    } catch {
      throw Self.toPigeonError(error)
    }
  }

  func setColorScheme(sessionId: String, colorScheme: String) throws {
    do {
      try core.setColorScheme(sessionId: sessionId, colorScheme: colorScheme)
    } catch {
      throw Self.toPigeonError(error)
    }
  }

  func updateHandlers(
    sessionId: String,
    sendKeys: [PNuxExternKey?],
    sourceKeys: [PNuxExternKey?],
    useDefaultAppAdapter: Bool,
    storeMode: String
  ) throws {
    do {
      let parsedMode = try NuxBridgeWire.parseStoreMode(storeMode)
      try core.updateHandlers(
        sessionId: sessionId,
        sendKeys: sendKeys.compactMap(Self.parsePigeonExternKey),
        sourceKeys: sourceKeys.compactMap(Self.parsePigeonExternKey),
        useDefaultAppAdapter: useDefaultAppAdapter,
        storeMode: parsedMode
      )
    } catch {
      throw Self.toPigeonError(error)
    }
  }

  func dismiss(sessionId: String, reason: String?, completion: @escaping (Result<Void, Error>) -> Void) {
    Task { @MainActor [weak self] in
      if let self {
        await self.core.dismiss(sessionId: sessionId, reason: reason)
      }
      completion(.success(()))
    }
  }

  @MainActor
  func disposeView(sessionId: String) {
    core.disposeView(sessionId: sessionId)
  }

  func completeExternCall(requestId: String, result: PNuxExternResult) {
    core.completeExternCall(requestId: requestId, result: Self.parseExternResult(result))
  }

  func completeStoreProduct(requestId: String, response: PNuxStoreProductResponse) {
    core.completeStoreProduct(requestId: requestId, result: Self.parseStoreProductResponse(response))
  }

  func completeStoreHas(requestId: String, response: PNuxStoreHasResponse) {
    core.completeStoreHas(requestId: requestId, result: Self.parseStoreHasResponse(response))
  }

  func completeStoreStatus(requestId: String, status: String) {
    core.completeStoreStatus(requestId: requestId, status: status)
  }

  func cancelAll(reason: String) {
    core.setEventSink(nil)
    core.cancelAll(reason: reason)
  }

  // MARK: - Event Dispatch

  private func dispatchEvent(_ event: NuxBridgeEvent) -> Bool {
    Task { @MainActor [weak self] in
      self?.deliverEventOnMainActor(event)
    }
    return true
  }

  @MainActor
  private func deliverEventOnMainActor(_ event: NuxBridgeEvent) {
    switch event {
    case .externCall(
      let sessionId,
      let requestId,
      let kind,
      let library,
      let name,
      let awaited,
      let arguments,
      _,
      _
    ):
      flutterApi.onNuxExternCall(
        request: PNuxExternCallRequest(
          requestId: requestId,
          sessionId: sessionId,
          kind: kind,
          library: library,
          name: name,
          awaited: awaited,
          argumentsJson: NuxBridgeWire.encodeValueMapJSON(arguments)
        )
      ) { _ in }

    case .storeProduct(let sessionId, let requestId, let productId, _, _):
      flutterApi.onNuxStoreRequest(
        request: PNuxStoreRequest(
          requestId: requestId,
          sessionId: sessionId,
          operation: "product",
          productId: productId
        )
      ) { _ in }

    case .storeHas(let sessionId, let requestId, let productId, _, _):
      flutterApi.onNuxStoreRequest(
        request: PNuxStoreRequest(
          requestId: requestId,
          sessionId: sessionId,
          operation: "has",
          productId: productId
        )
      ) { _ in }

    case .storePurchase(let sessionId, let requestId, let productId, _, _):
      flutterApi.onNuxStoreRequest(
        request: PNuxStoreRequest(
          requestId: requestId,
          sessionId: sessionId,
          operation: "purchase",
          productId: productId
        )
      ) { _ in }

    case .storeRestore(let sessionId, let requestId, _, _):
      flutterApi.onNuxStoreRequest(
        request: PNuxStoreRequest(
          requestId: requestId,
          sessionId: sessionId,
          operation: "restore",
          productId: nil
        )
      ) { _ in }

    case .outcome(let sessionId, let outcome):
      flutterApi.onNuxOutcome(event: Self.encodeOutcome(sessionId: sessionId, outcome: outcome)) { _ in }

    case .intrinsicSize(let sessionId, let width, let height):
      flutterApi.onNuxIntrinsicSize(
        event: PNuxIntrinsicSizeEvent(sessionId: sessionId, width: width, height: height)
      ) { _ in }
    }
  }

  // MARK: - Pigeon Conversion Helpers

  private static func parsePigeonExternKey(_ key: PNuxExternKey?) -> NuxExternKey? {
    guard let key, let name = key.name, !name.isEmpty else { return nil }
    return NuxExternKey(library: key.library, name: name)
  }

  private static func parseExternResult(_ result: PNuxExternResult) -> NuxExternResult {
    switch result.kind {
    case "ok":
      guard let valueJson = result.valueJson, !valueJson.isEmpty else {
        return .ok(nil)
      }
      do {
        let obj = try NuxBridgeWire.parseJSONObject(valueJson, label: "externResult.value")
        return .ok(try NuxBridgeWire.parseValue(obj))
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
        return .fields(try items.map { try NuxBridgeWire.parseValue($0) })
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
      return .failure(NuxBridgeWire.parseStoreError(code: errorCode, message: response.errorMessage))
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

  private static func parseStoreHasResponse(_ response: PNuxStoreHasResponse) -> Result<Bool, Error> {
    if let errorCode = response.errorCode {
      return .failure(NuxBridgeWire.parseStoreError(code: errorCode, message: response.errorMessage))
    }
    return .success(response.owned ?? false)
  }

  private static func encodeOutcome(sessionId: String, outcome: NuxOutcome) -> PNuxOutcomeEvent {
    switch outcome {
    case .exited:
      return PNuxOutcomeEvent(sessionId: sessionId, kind: "exited")
    case .dismissed(let reason):
      return PNuxOutcomeEvent(sessionId: sessionId, kind: "dismissed", reason: reason)
    case .failed(let error):
      let (code, message) = NuxBridgeWire.errorCodeAndMessage(error)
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
    let (code, message) = NuxBridgeWire.errorCodeAndMessage(error)
    return PigeonError(code: code, message: message, details: nil)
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

private final class FlutterNuxPlatformView: NSObject, FlutterPlatformView {
  private let sessionId: String
  private let container: UIView
  private let onDispose: (String) -> Void

  init(sessionId: String, container: UIView, onDispose: @escaping (String) -> Void) {
    self.sessionId = sessionId
    self.container = container
    self.onDispose = onDispose
    super.init()
  }

  deinit {
    onDispose(sessionId)
  }

  func view() -> UIView { container }
}
#endif
