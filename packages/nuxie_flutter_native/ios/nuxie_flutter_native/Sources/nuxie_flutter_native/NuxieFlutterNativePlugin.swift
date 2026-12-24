import Foundation
import Combine

#if os(iOS)
import Flutter
import UIKit
#elseif os(macOS)
import FlutterMacOS
#endif

#if canImport(Nuxie)
import Nuxie
#endif

public final class NuxieFlutterNativePlugin: NSObject, FlutterPlugin, PNuxieHostApi {
  private let flutterApi: PNuxieFlutterApi

#if canImport(Nuxie)
  private lazy var purchaseBridge = FlutterPurchaseDelegateBridge { [weak self] request in
    Task { @MainActor [weak self] in
      guard let self else { return }
      switch request {
      case .purchase(let value):
        self.flutterApi.onPurchaseRequest(request: value) { _ in }
      case .restore(let value):
        self.flutterApi.onRestoreRequest(request: value) { _ in }
      }
    }
  }

  @MainActor
  private lazy var delegateBridge = FlutterNuxieDelegate(
    flutterApi: flutterApi,
    activeSession: { [weak self] in
      guard let self, Self.owner === self else { return nil }
      return self.currentSession
    }
  )
#endif

#if os(iOS) && canImport(Nux)
  private let standaloneBridge: FlutterNuxStandaloneBridge
#endif

#if os(iOS)
  init(
    binaryMessenger: FlutterBinaryMessenger,
    lookupAsset: @escaping (String, String?) -> String = { key, _ in key },
    viewControllerProvider: @escaping @MainActor () -> UIViewController? = { nil }
  ) {
    let api = PNuxieFlutterApi(binaryMessenger: binaryMessenger)
    flutterApi = api
#if canImport(Nux)
    standaloneBridge = FlutterNuxStandaloneBridge(
      flutterApi: api,
      lookupAsset: lookupAsset,
      viewControllerProvider: viewControllerProvider
    )
#endif
    super.init()
  }
#else
  init(
    binaryMessenger: FlutterBinaryMessenger,
    lookupAsset: @escaping (String, String?) -> String = { key, _ in key }
  ) {
    let api = PNuxieFlutterApi(binaryMessenger: binaryMessenger)
    flutterApi = api
    super.init()
  }
#endif

  deinit {
    snapshotSubscription?.cancel()
    previewSubscription?.cancel()
    inactiveRefreshTask?.cancel()
    currentSession = nil
#if canImport(Nuxie)
    lastInactiveSnapshot = nil
    exitStartedAtRevision = nil
    purchaseBridge.cancelPending(reason: "engine_detached")
#endif
#if os(iOS) && canImport(Nux)
    standaloneBridge.cancelAll(reason: "engine_detached")
#endif
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
#if os(iOS)
    let plugin = NuxieFlutterNativePlugin(
      binaryMessenger: registrar.messenger(),
      lookupAsset: { assetKey, package in
        if let package, !package.isEmpty {
          return registrar.lookupKey(forAsset: assetKey, fromPackage: package)
        }
        return registrar.lookupKey(forAsset: assetKey)
      },
      viewControllerProvider: { [weak registrar] in
        registrar?.viewController
      }
    )
#else
    let plugin = NuxieFlutterNativePlugin(
      binaryMessenger: registrar.messenger(),
      lookupAsset: { assetKey, package in
        if let package, !package.isEmpty {
          return registrar.lookupKey(forAsset: assetKey, fromPackage: package)
        }
        return registrar.lookupKey(forAsset: assetKey)
      }
    )
#endif
    PNuxieHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
#if os(iOS) && canImport(Nux)
    registrar.register(
      FlutterNuxPlatformViewFactory(bridge: plugin.standaloneBridge),
      withId: "io.nuxie.flutter/nux_view"
    )
#endif
  }

  private var snapshotSubscription: AnyCancellable?
  private var previewSubscription: AnyCancellable?
  private var inactiveRefreshTask: Task<Void, Never>?
  private var currentSession: String?
#if canImport(Nuxie)
  private var lastInactiveSnapshot: FeatureInfo.Snapshot?
  private var exitStartedAtRevision: UInt64?
  private var cachedWebSessions: [String: WebSession] = [:]
  private var cachedWebSessionOrder: [String] = []
#endif
  private static var configurationKey: String?
#if DEBUG && canImport(Nuxie)
  /// Native test-host seam. The Dart API never accepts endpoint overrides.
  public static var configureDevelopmentHost: ((NuxieConfiguration) -> Void)?
#endif
  private static weak var owner: NuxieFlutterNativePlugin?

  func configure(request: PConfigureRequest, completion: @escaping (Result<PVersions, Error>) -> Void) {
#if canImport(Nuxie)
    Task { @MainActor in
      do {
        guard let apiKey = request.apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let session = request.session else {
          throw bridgeError("invalidConfiguration", "API key and session are required")
        }
        if let owner = Self.owner, owner !== self {
          throw bridgeError("engineAlreadyAttached", "Nuxie is owned by another Flutter engine")
        }
        let key = [
          apiKey,
          request.environment ?? "production",
          request.logLevel ?? "warning",
          String(request.experiencesEnabled ?? true),
          request.purchaseHandlingMode ?? "full",
          String(request.usingPurchaseController ?? false),
          request.previewMode ?? "automatic",
          String(request.previewOverlayEnabled ?? true),
          request.previewUrlScheme ?? "",
        ].joined(separator: "\u{0}")
        if let previous = Self.configurationKey, previous != key {
          throw bridgeError("alreadyConfigured", "Native configuration differs; shutdown first")
        }
        if NuxieSDK.shared.isSetup && Self.configurationKey == nil {
          throw bridgeError("alreadyConfigured", "Native SDK was configured outside this bridge")
        }
        Self.owner = self
        self.currentSession = session
        self.purchaseBridge.cancelPending(reason: "session_replaced")
        self.snapshotSubscription?.cancel()
        self.previewSubscription?.cancel()
        self.inactiveRefreshTask?.cancel()
        self.inactiveRefreshTask = nil
        self.lastInactiveSnapshot = nil
        self.exitStartedAtRevision = nil
        self.clearWebSessionCache()
        let configuration = self.configuration(apiKey: apiKey, request: request)
#if DEBUG
        Self.configureDevelopmentHost?(configuration)
#endif
        NuxieSDK.shared.delegate = self.delegateBridge
        if NuxieSDK.shared.isSetup {
          NuxieSDK.shared.setPurchaseDelegate(configuration.purchaseDelegate)
        } else {
          try NuxieSDK.shared.setup(with: configuration)
        }
        Self.configurationKey = key
        if case .inactive = NuxieSDK.shared.preview.state,
           NuxieSDK.shared.features.snapshot.state != .unknown {
          self.lastInactiveSnapshot = NuxieSDK.shared.features.snapshot
        }
        let emitSnapshot: (FeatureInfo.Snapshot) -> Void = { [weak self] value in
          guard let self, self.currentSession == session else { return }
          let stateName = switch value.state {
          case .unknown: "unknown"
          case .reconciling: "reconciling"
          case .ready: "ready"
          }
          self.flutterApi.onFeatureSnapshot(snapshot: PFeatureSnapshot(
            session: session,
            identityGeneration: Int64(value.identityGeneration),
            revision: Int64(value.revision),
            state: stateName,
            all: Dictionary(uniqueKeysWithValues: value.all.map { (Optional($0.key), Optional($0.value.pigeon)) })
          )) { _ in }
        }
        var lastRuntimeKey: String?
        var endedAtSnapshotRevision: UInt64?
        self.previewSubscription = NuxieSDK.shared.preview.$state.sink { [weak self] value in
          guard let self, self.currentSession == session else { return }
          self.inactiveRefreshTask?.cancel()
          self.inactiveRefreshTask = nil
          let previousKey = lastRuntimeKey
          let nextRuntimeKey = value.runtimeTransitionKey
          let runtimeChanged = previousKey != nil && previousKey != nextRuntimeKey
          if runtimeChanged {
            self.clearWebSessionCache()
          }
          lastRuntimeKey = nextRuntimeKey
          var restoredInactiveSnapshot: FeatureInfo.Snapshot?
          var needsInactiveFallback = false
          switch value {
          case .ended:
            endedAtSnapshotRevision = NuxieSDK.shared.features.snapshot.revision
            self.exitStartedAtRevision = nil
          case .active:
            endedAtSnapshotRevision = nil
            self.exitStartedAtRevision = nil
          case .inactive:
            let priorEndedRevision = endedAtSnapshotRevision
            endedAtSnapshotRevision = nil
            let priorExitRevision = self.exitStartedAtRevision
            self.exitStartedAtRevision = nil
            if runtimeChanged {
              let currentSnapshot = NuxieSDK.shared.features.snapshot
              let guaranteedFreshProduction =
                (priorEndedRevision != nil && currentSnapshot.revision > priorEndedRevision!) ||
                (priorExitRevision != nil && currentSnapshot.revision > priorExitRevision!)
              if guaranteedFreshProduction {
                self.lastInactiveSnapshot = currentSnapshot.state == .unknown ? nil : currentSnapshot
                restoredInactiveSnapshot = currentSnapshot
              } else if let savedProduction = self.lastInactiveSnapshot {
                restoredInactiveSnapshot = FeatureInfo.Snapshot(
                  all: savedProduction.all,
                  state: savedProduction.state,
                  identityGeneration: savedProduction.identityGeneration,
                  revision: currentSnapshot.revision
                )
              } else {
                needsInactiveFallback = true
              }
            }
          }
          self.flutterApi.onPreviewSessionState(
            event: PPreviewSessionStateEvent(
              session: session,
              state: value.pigeon
            )
          ) { _ in }
          if let restoredInactiveSnapshot {
            emitSnapshot(restoredInactiveSnapshot)
          } else if needsInactiveFallback {
            let baselineRevision = NuxieSDK.shared.features.snapshot.revision
            self.inactiveRefreshTask = Task { @MainActor [weak self] in
              guard let self, !Task.isCancelled, self.currentSession == session else { return }
              guard case .inactive = NuxieSDK.shared.preview.state else { return }
              if let refreshed = try? await NuxieSDK.shared.refreshFeatures() {
                guard !Task.isCancelled, self.currentSession == session else { return }
                guard case .inactive = NuxieSDK.shared.preview.state else { return }
                let latest = NuxieSDK.shared.features.snapshot
                if latest.revision == baselineRevision {
                  let restored = FeatureInfo.Snapshot(
                    all: refreshed,
                    state: .ready,
                    identityGeneration: latest.identityGeneration,
                    revision: latest.revision
                  )
                  self.lastInactiveSnapshot = restored
                  emitSnapshot(restored)
                }
                return
              }
              guard !Task.isCancelled, self.currentSession == session else { return }
              guard case .inactive = NuxieSDK.shared.preview.state else { return }
              let latest = NuxieSDK.shared.features.snapshot
              guard latest.revision == baselineRevision, latest.state == .ready else { return }
              if latest.all.isEmpty {
                self.lastInactiveSnapshot = latest
                emitSnapshot(latest)
                return
              }
              var verified: [String: FeatureAccess] = [:]
              for key in latest.all.keys {
                guard let access = try? await NuxieSDK.shared.hasFeature(key, requiredBalance: 1, refresh: false) else {
                  return
                }
                guard !Task.isCancelled, self.currentSession == session else { return }
                guard case .inactive = NuxieSDK.shared.preview.state else { return }
                verified[key] = access
              }
              let postVerify = NuxieSDK.shared.features.snapshot
              if postVerify.revision == baselineRevision {
                let restored = FeatureInfo.Snapshot(
                  all: verified,
                  state: .ready,
                  identityGeneration: postVerify.identityGeneration,
                  revision: postVerify.revision
                )
                self.lastInactiveSnapshot = restored
                emitSnapshot(restored)
              }
            }
          }
        }
        self.snapshotSubscription = NuxieSDK.shared.features.$snapshot.sink { [weak self] value in
          guard let self, self.currentSession == session else { return }
          if case .ended = NuxieSDK.shared.preview.state {
            return
          }
          if case .inactive = NuxieSDK.shared.preview.state, value.state != .unknown {
            self.lastInactiveSnapshot = value
          }
          emitSnapshot(value)
        }
        completion(.success(PVersions(nativeVersion: NuxieSDK.shared.version, contract: 5)))
      } catch {
        if !NuxieSDK.shared.isSetup {
          self.snapshotSubscription?.cancel()
          self.previewSubscription?.cancel()
          self.inactiveRefreshTask?.cancel()
          self.inactiveRefreshTask = nil
          self.lastInactiveSnapshot = nil
          self.exitStartedAtRevision = nil
          Self.owner = nil
          self.currentSession = nil
        }
        completion(.failure(error))
      }
    }
#else
    completion(.failure(bridgeError("nativeUnavailable", "Nuxie iOS SDK is not linked")))
#endif
  }

  func restorePurchases(completion: @escaping (Result<PRestoreResult, Error>) -> Void) {
#if canImport(Nuxie)
    Task { @MainActor in
      let result = await NuxieSDK.shared.restorePurchases()
      switch result {
      case .restored: completion(.success(PRestoreResult(type: "restored")))
      case .noPurchases: completion(.success(PRestoreResult(type: "no_purchases")))
      case .failed: completion(.success(PRestoreResult(type: "failed", message: "restoreFailed")))
      }
    }
#else
    completion(.failure(bridgeError("nativeUnavailable", "Nuxie iOS SDK is not linked")))
#endif
  }

  func shutdown(completion: @escaping (Result<Void, Error>) -> Void) {
#if canImport(Nuxie)
    snapshotSubscription?.cancel()
    snapshotSubscription = nil
    previewSubscription?.cancel()
    previewSubscription = nil
    inactiveRefreshTask?.cancel()
    inactiveRefreshTask = nil
    lastInactiveSnapshot = nil
    exitStartedAtRevision = nil
    Self.configurationKey = nil
    Self.owner = nil
    currentSession = nil
    purchaseBridge.cancelPending(reason: "sdk_shutdown")
    Task {
      await MainActor.run { self.clearWebSessionCache() }
      await NuxieSDK.shared.shutdown()
      await MainActor.run {
        NuxieSDK.shared.delegate = nil
      }
      completion(.success(()))
    }
#else
    completion(.success(()))
#endif
  }

  func identify(
    distinctId: String,
    userProperties: [String?: Any?]?,
    userPropertiesSetOnce: [String?: Any?]?,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
#if canImport(Nuxie)
    let props = userProperties?.stringKeyed
    let propsOnce = userPropertiesSetOnce?.stringKeyed
    Task { @MainActor in
      let trimmedId = distinctId.trimmingCharacters(in: .whitespacesAndNewlines)
      if !NuxieSDK.shared.isIdentified || NuxieSDK.shared.getDistinctId() != trimmedId {
        self.clearWebSessionCache()
        if case .inactive = NuxieSDK.shared.preview.state {
          self.lastInactiveSnapshot = nil
        }
      }
      NuxieSDK.shared.identify(
        distinctId,
        userProperties: props,
        userPropertiesSetOnce: propsOnce
      )
      completion(.success(()))
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func reset(completion: @escaping (Result<Void, Error>) -> Void) {
#if canImport(Nuxie)
    Task {
      await MainActor.run {
        self.clearWebSessionCache()
        if case .inactive = NuxieSDK.shared.preview.state {
          self.lastInactiveSnapshot = nil
        }
      }
      await NuxieSDK.shared.reset()
      completion(.success(()))
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func getDistinctId(completion: @escaping (Result<String, Error>) -> Void) {
#if canImport(Nuxie)
    completion(.success(NuxieSDK.shared.getDistinctId()))
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func getAnonymousId(completion: @escaping (Result<String, Error>) -> Void) {
#if canImport(Nuxie)
    completion(.success(NuxieSDK.shared.getAnonymousId()))
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func getIsIdentified(completion: @escaping (Result<Bool, Error>) -> Void) {
#if canImport(Nuxie)
    completion(.success(NuxieSDK.shared.isIdentified))
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func trigger(event: String, properties: [String?: Any?]?) throws {
#if canImport(Nuxie)
    NuxieSDK.shared.trigger(event, properties: properties?.stringKeyed)
#endif
  }

  func dismiss(completion: @escaping (Result<Void, Error>) -> Void) {
#if canImport(Nuxie)
    Task { @MainActor in
      await NuxieSDK.shared.dismiss()
      completion(.success(()))
    }
#else
    completion(.success(()))
#endif
  }

  func navigate(url: String, completion: @escaping (Result<Bool, Error>) -> Void) {
#if canImport(Nuxie)
    Task { @MainActor in
      guard let parsed = URL(string: url) else {
        completion(.success(false))
        return
      }
      completion(.success(NuxieSDK.shared.navigate(to: parsed)))
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func canHandleWebClaimUrl(
    url: String,
    claimQueryParameter: String?,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
#if canImport(Nuxie)
    guard let parsed = URL(string: url) else {
      completion(.success(false))
      return
    }
    completion(.success(NuxieSDK.shared.canHandleWebClaimURL(parsed, claimQueryParameter: claimQueryParameter)))
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func canHandlePreviewUrl(
    url: String,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
#if canImport(Nuxie)
    guard let parsed = URL(string: url) else {
      completion(.success(false))
      return
    }
    completion(.success(NuxieSDK.shared.canHandlePreviewURL(parsed)))
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func handleDeepLink(
    url: String,
    claimQueryParameter: String?,
    completion: @escaping (Result<PDeepLinkResult?, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        guard let parsed = URL(string: url) else {
          completion(.success(nil))
          return
        }
        let result = try await NuxieSDK.shared.handleDeepLink(parsed, claimQueryParameter: claimQueryParameter)
        completion(.success(result?.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func handleIntent(
    claimQueryParameter: String?,
    completion: @escaping (Result<PDeepLinkResult?, Error>) -> Void
  ) {
    completion(.success(nil))
  }

  func startPreviewSession(
    token: String,
    deviceName: String?,
    completion: @escaping (Result<PPreviewSession, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let info = try await NuxieSDK.shared.startPreviewSession(
          token: token,
          deviceName: deviceName
        )
        completion(.success(info.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func resetPreviewSession(
    resetClock: Bool,
    completion: @escaping (Result<PPreviewSession, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let info = try await NuxieSDK.shared.resetPreviewSession(resetClock: resetClock)
        completion(.success(info.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func exitPreviewSession(
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task { @MainActor in
      self.exitStartedAtRevision = NuxieSDK.shared.features.snapshot.revision
      defer { self.exitStartedAtRevision = nil }
      await NuxieSDK.shared.exitPreviewSession()
      completion(.success(()))
    }
#else
    completion(.success(()))
#endif
  }

  func redeemWebClaimUrl(
    url: String,
    claimQueryParameter: String?,
    completion: @escaping (Result<PWebClaimRedemptionResult, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        guard let parsed = URL(string: url) else {
          throw WebFunnelError(
            code: "invalid_url",
            message: "URL does not carry a valid web claim token.",
            isRetryable: false
          )
        }
        let result = try await NuxieSDK.shared.redeemWebClaim(
          url: parsed,
          claimQueryParameter: claimQueryParameter
        )
        completion(.success(result.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func redeemWebClaimToken(
    token: String,
    completion: @escaping (Result<PWebClaimRedemptionResult, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let result = try await NuxieSDK.shared.redeemWebClaim(token: token)
        completion(.success(result.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func prepareWebSession(
    request: PWebSessionRequest,
    completion: @escaping (Result<PWebSession, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let nativeRequest = try makeWebSessionRequest(request)
        let session = try await NuxieSDK.shared.prepareWebSession(nativeRequest)
        await MainActor.run { self.cacheWebSession(session) }
        completion(.success(session.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func openWebSession(
    session: PWebSession,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let nativeSession = try await MainActor.run { try self.resolveWebSession(session) }
        try await NuxieSDK.shared.openWebSession(nativeSession)
        completion(.success(()))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func openWebSessionFromRequest(
    request: PWebSessionRequest,
    completion: @escaping (Result<PWebSession, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let nativeRequest = try makeWebSessionRequest(request)
        let session = try await NuxieSDK.shared.openWebSession(nativeRequest)
        await MainActor.run { self.cacheWebSession(session) }
        completion(.success(session.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func getWebSessionStatus(
    sessionId: String,
    completion: @escaping (Result<PWebSessionStatus, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let status = try await NuxieSDK.shared.getWebSessionStatus(sessionId: sessionId)
        completion(.success(status.pigeon))
      } catch {
        completion(.failure(mapNativeError(error)))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func reconcilePendingWebSession(
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      await NuxieSDK.shared.reconcilePendingWebSession()
      completion(.success(()))
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func hasFeature(
    featureId: String,
    requiredBalance: Int64,
    refresh: Bool,
    completion: @escaping (Result<PFeatureAccess, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let access = try await NuxieSDK.shared.hasFeature(
          featureId,
          requiredBalance: Int(requiredBalance),
          refresh: refresh
        )
        completion(.success(access.pigeon))
      } catch {
        completion(.failure(error))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func spendFeature(
    featureId: String,
    amount: Int64,
    operation: String?,
    completion: @escaping (Result<PSpendResult, Error>) -> Void
  ) {
#if canImport(Nuxie)
    Task {
      do {
        let result: SpendResult
        if let operation {
          result = try await NuxieSDK.shared.spendFeature(
            featureId,
            amount: Int(amount),
            operation: operation
          )
        } else {
          result = try await NuxieSDK.shared.spendFeature(
            featureId,
            amount: Int(amount)
          )
        }
        completion(.success(result.pigeon))
      } catch {
        completion(.failure(error))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func refreshFeatures(completion: @escaping (Result<[String?: PFeatureAccess?], Error>) -> Void) {
#if canImport(Nuxie)
    Task {
      do {
        let features = try await NuxieSDK.shared.refreshFeatures()
        let mapped = Dictionary(uniqueKeysWithValues: features.map { (Optional($0.key), Optional($0.value.pigeon)) })
        completion(.success(mapped))
      } catch {
        completion(.failure(error))
      }
    }
#else
    completion(.failure(bridgeError("NATIVE_SDK_UNAVAILABLE", "Nuxie iOS SDK is not linked")))
#endif
  }

  func completePurchase(requestId: String, result: PPurchaseResult) throws {
#if canImport(Nuxie)
    purchaseBridge.completePurchase(requestId: requestId, result: result)
#endif
  }

  func completeRestore(requestId: String, result: PRestoreResult) throws {
#if canImport(Nuxie)
    purchaseBridge.completeRestore(requestId: requestId, result: result)
#endif
  }

  func nuxPreload(sourceJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
#if os(iOS) && canImport(Nux)
    standaloneBridge.preload(sourceJson: sourceJson, completion: completion)
#else
    completion(.failure(bridgeError("nativeUnavailable", "Standalone Nux iOS module is not linked")))
#endif
  }

  func nuxPresent(startPayloadJson: String, completion: @escaping (Result<Void, Error>) -> Void) {
#if os(iOS) && canImport(Nux)
    standaloneBridge.present(startPayloadJson: startPayloadJson, completion: completion)
#else
    completion(.failure(bridgeError("nativeUnavailable", "Standalone Nux iOS module is not linked")))
#endif
  }

  func nuxUpdateResources(sessionId: String, resourcesJson: String) throws {
#if os(iOS) && canImport(Nux)
    try standaloneBridge.updateResources(sessionId: sessionId, resourcesJson: resourcesJson)
#endif
  }

  func nuxSetColorScheme(sessionId: String, colorScheme: String) throws {
#if os(iOS) && canImport(Nux)
    try standaloneBridge.setColorScheme(sessionId: sessionId, colorScheme: colorScheme)
#endif
  }

  func nuxUpdateHandlers(
    sessionId: String,
    sendKeys: [PNuxExternKey?],
    sourceKeys: [PNuxExternKey?],
    useDefaultAppAdapter: Bool,
    storeMode: String
  ) throws {
#if os(iOS) && canImport(Nux)
    try standaloneBridge.updateHandlers(
      sessionId: sessionId,
      sendKeys: sendKeys,
      sourceKeys: sourceKeys,
      useDefaultAppAdapter: useDefaultAppAdapter,
      storeMode: storeMode
    )
#endif
  }

  func nuxDismiss(sessionId: String, reason: String?, completion: @escaping (Result<Void, Error>) -> Void) {
#if os(iOS) && canImport(Nux)
    standaloneBridge.dismiss(sessionId: sessionId, reason: reason, completion: completion)
#else
    completion(.success(()))
#endif
  }

  func nuxHandleBackPress(sessionId: String, completion: @escaping (Result<Bool, Error>) -> Void) {
    completion(.success(false))
  }

  func nuxDisposeView(sessionId: String) throws {
#if os(iOS) && canImport(Nux)
    Task { @MainActor in
      self.standaloneBridge.disposeView(sessionId: sessionId)
    }
#endif
  }

  func completeNuxExternCall(requestId: String, result: PNuxExternResult) throws {
#if os(iOS) && canImport(Nux)
    standaloneBridge.completeExternCall(requestId: requestId, result: result)
#endif
  }

  func completeNuxStoreProduct(requestId: String, response: PNuxStoreProductResponse) throws {
#if os(iOS) && canImport(Nux)
    standaloneBridge.completeStoreProduct(requestId: requestId, response: response)
#endif
  }

  func completeNuxStoreHas(requestId: String, response: PNuxStoreHasResponse) throws {
#if os(iOS) && canImport(Nux)
    standaloneBridge.completeStoreHas(requestId: requestId, response: response)
#endif
  }

  func completeNuxStoreStatus(requestId: String, status: String) throws {
#if os(iOS) && canImport(Nux)
    standaloneBridge.completeStoreStatus(requestId: requestId, status: status)
#endif
  }

#if canImport(Nuxie)
  @MainActor
  private func configuration(
    apiKey: String,
    request: PConfigureRequest
  ) -> NuxieConfiguration {
    let value = NuxieConfiguration(apiKey: apiKey)
    value.environment = request.environment == "development" ? .development : .production
    if let logLevel = request.logLevel {
      value.logLevel = switch logLevel {
      case "verbose": .verbose
      case "debug": .debug
      case "info": .info
      case "error": .error
      case "none": .none
      default: .warning
      }
    }
    value.experiencesEnabled = request.experiencesEnabled ?? true
    value.showPreviewOverlay = request.previewOverlayEnabled ?? true
    value.previewMode = switch request.previewMode {
    case "enabled": .enabled
    case "disabled": .disabled
    default: .automatic
    }
    value.purchaseHandlingMode = request.purchaseHandlingMode == "observer" ? .observer : .full
    if request.usingPurchaseController == true {
      value.purchaseDelegate = purchaseBridge
    }
    return value
  }

  @MainActor
  private func cacheWebSession(_ session: WebSession) {
    if cachedWebSessions[session.sessionId] == nil {
      cachedWebSessionOrder.append(session.sessionId)
    }
    cachedWebSessions[session.sessionId] = session
    while cachedWebSessionOrder.count > 64 {
      let oldest = cachedWebSessionOrder.removeFirst()
      cachedWebSessions.removeValue(forKey: oldest)
    }
  }

  @MainActor
  private func clearWebSessionCache() {
    cachedWebSessions.removeAll()
    cachedWebSessionOrder.removeAll()
  }

  @MainActor
  private func resolveWebSession(_ session: PWebSession) throws -> WebSession {
    guard let sessionId = session.sessionId, !sessionId.isEmpty,
          let rawUrl = session.sessionUrl, let url = URL(string: rawUrl),
          let expiresAtMs = session.expiresAtMs else {
      throw bridgeError("invalidArgument", "Web session requires sessionId, sessionUrl, and expiresAtMs")
    }
    if let cached = cachedWebSessions[sessionId],
       cached.sessionUrl.absoluteString == url.absoluteString,
       Int64((cached.expiresAt.timeIntervalSince1970 * 1_000).rounded()) == expiresAtMs,
       cached.precreatedStripeSessionId == session.precreatedStripeSessionId {
      return cached
    }
    throw WebFunnelError(
      code: "web_session_identity_mismatch",
      message: "Web session is no longer active or belongs to a different account; prepare a fresh session.",
      isRetryable: false
    )
  }
#endif
}

private func bridgeError(_ code: String, _ message: String) -> PigeonError {
  PigeonError(code: code, message: message, details: nil)
}

private extension Dictionary where Key == String?, Value == Any? {
  var stringKeyed: [String: Any] {
    reduce(into: [:]) { result, entry in
      if let key = entry.key, let value = entry.value {
        result[key] = value
      }
    }
  }
}

#if canImport(Nuxie)
@MainActor
private final class FlutterNuxieDelegate: NuxieDelegate {
  private let flutterApi: PNuxieFlutterApi
  private let activeSession: () -> String?

  init(flutterApi: PNuxieFlutterApi, activeSession: @escaping () -> String?) {
    self.flutterApi = flutterApi
    self.activeSession = activeSession
  }

  func nuxie(_ sdk: NuxieSDK, didRequestAppAction action: AppAction) {
    guard activeSession() != nil else { return }
    flutterApi.onAppAction(
      action: PAppAction(
        name: action.name,
        payload: action.payload?.reduce(into: [:]) { result, entry in
          result[entry.key] = entry.value.bridgeValue
        },
        experience: PExperienceRef(
          experienceId: action.experience.experienceId,
          experienceVersion: action.experience.experienceVersion
        )
      )
    ) { _ in }
  }

  func nuxie(_ sdk: NuxieSDK, didRedeemWebClaim result: WebClaimRedemptionResult) {
    guard let session = activeSession() else { return }
    flutterApi.onWebClaimRedeemed(
      event: PWebClaimRedemptionEvent(
        session: session,
        identityGeneration: Int64(sdk.features.snapshot.identityGeneration),
        result: result.pigeon
      )
    ) { _ in }
  }

  func nuxie(_ sdk: NuxieSDK, didFailWebClaim error: WebFunnelError) {
    guard let session = activeSession() else { return }
    let retryAfterMs: Int64? = error.retryAfter.flatMap { retryAfter in
      let ms = (retryAfter * 1_000).rounded()
      guard ms.isFinite, ms >= 0, ms < Double(Int64.max) else { return nil }
      return Int64(ms)
    }
    flutterApi.onWebClaimFailed(
      event: PWebClaimFailureEvent(
        session: session,
        identityGeneration: Int64(sdk.features.snapshot.identityGeneration),
        code: error.code,
        message: error.message,
        statusCode: error.statusCode.map(Int64.init),
        manageUrl: error.manageURL?.absoluteString,
        retryAfterMs: retryAfterMs,
        isRetryable: error.isRetryable
      )
    ) { _ in }
  }
}

private func mapNativeError(_ error: Error) -> Error {
  if let webError = error as? WebFunnelError {
    var details: [String: Any] = [
      "isWebFunnelError": true,
      "code": webError.code,
      "message": webError.message,
      "isRetryable": webError.isRetryable,
    ]
    if let statusCode = webError.statusCode {
      details["statusCode"] = statusCode
    }
    if let manageURL = webError.manageURL {
      details["manageUrl"] = manageURL.absoluteString
    }
    if let retryAfter = webError.retryAfter {
      let ms = (retryAfter * 1_000).rounded()
      if ms.isFinite && ms >= 0 && ms < Double(Int64.max) {
        details["retryAfterMs"] = Int64(ms)
      }
    }
    return PigeonError(code: webError.code, message: webError.message, details: details)
  }
  if let previewError = error as? PreviewSessionError {
    let code: String = switch previewError {
    case .notConfigured: "notConfigured"
    case .previewDisabledInBuild: "previewDisabledInBuild"
    case .userCancelled: "previewUserCancelled"
    case .invalidPreviewURL: "invalidPreviewUrl"
    case .invalidBootstrapToken: "invalidBootstrapToken"
    case .overrideDisabled: "previewOverrideDisabled"
    case .draftBuildRequired: "draftBuildRequired"
    case .sessionRequired: "previewSessionNotActive"
    case .sessionEnded: "previewSessionEnded"
    case .networkError: "networkError"
    }
    return PigeonError(
      code: code,
      message: previewError.errorDescription ?? "Preview session operation failed.",
      details: nil
    )
  }
  return error
}

private extension PreviewSessionInfo {
  var pigeon: PPreviewSession {
    PPreviewSession(
      sessionId: sessionId,
      targetKind: targetKind.rawValue,
      draftId: draftId,
      draftName: draftName,
      draftSlug: draftSlug,
      targetReleaseId: targetReleaseId,
      pinMode: pinMode.rawValue,
      buildId: buildId,
      stateGeneration: Int64(stateGeneration),
      clockOffsetSecs: clockOffsetSecs,
      expiresAtMs: Int64((expiresAt.timeIntervalSince1970 * 1_000).rounded()),
      initialExperienceId: initialExperienceId,
      lastPushedExperienceId: lastPushedExperienceId,
      pushSeq: Int64(pushSeq),
      deviceName: deviceName,
      namespace: namespace
    )
  }
}

private extension PreviewSessionState {
  var runtimeTransitionKey: String {
    switch self {
    case .inactive:
      return "inactive"
    case .active(let info):
      return "active:\(info.sessionId):\(info.stateGeneration)"
    case .ended(_, let reason):
      return "ended:\(reason.rawValue)"
    }
  }

  var pigeon: PPreviewSessionState {
    switch self {
    case .inactive:
      return PPreviewSessionState(status: "inactive")
    case .active(let info):
      return PPreviewSessionState(status: "active", session: info.pigeon)
    case .ended(let info, let reason):
      return PPreviewSessionState(
        status: "ended",
        session: info?.pigeon,
        reason: reason.rawValue,
        message: reason.displayMessage
      )
    }
  }
}

private extension NuxieDeepLinkResult {
  var pigeon: PDeepLinkResult {
    switch self {
    case .previewSession(let info):
      return PDeepLinkResult(kind: "preview", previewSession: info.pigeon)
    case .webClaim(let claim):
      return PDeepLinkResult(kind: "webClaim", webClaim: claim.pigeon)
    }
  }
}

private func encodeOptionalWebJSONObject(_ values: [String: WebJSONValue]?) -> String? {
  guard let values else { return nil }
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  guard let data = try? encoder.encode(values) else { return nil }
  return String(decoding: data, as: UTF8.self)
}

private func decodeWebJSONObject(_ raw: String?) throws -> [String: WebJSONValue]? {
  guard let raw, !raw.isEmpty else { return nil }
  guard let data = raw.data(using: .utf8) else {
    throw bridgeError("invalidArgument", "persistedStateJson must be valid UTF-8")
  }
  do {
    return try JSONDecoder().decode([String: WebJSONValue].self, from: data)
  } catch {
    throw bridgeError(
      "invalidArgument",
      "persistedStateJson must be a valid JSON object: \(error.localizedDescription)"
    )
  }
}

private func makeWebSessionRequest(_ request: PWebSessionRequest) throws -> WebSessionRequest {
  let targetParams: [String: String]? = request.targetParams.flatMap { raw in
    var mapped: [String: String] = [:]
    for (rawKey, rawValue) in raw {
      if let key = rawKey, let value = rawValue {
        mapped[key] = value
      }
    }
    return mapped.isEmpty ? nil : mapped
  }
  let persistedState = try decodeWebJSONObject(request.persistedStateJson)
  return WebSessionRequest(
    authoredExperienceId: request.authoredExperienceId,
    experienceId: request.experienceId,
    experienceVersionId: request.experienceVersionId,
    targetRoute: request.targetRoute,
    targetParams: targetParams,
    targetQuery: request.targetQuery,
    persistedState: persistedState,
    productId: request.productId,
    locale: request.locale,
    customerEmail: request.customerEmail
  )
}

private extension WebClaimFeatureAccess {
  var pigeon: PWebClaimFeatureAccess {
    PWebClaimFeatureAccess(
      active: active,
      unlimited: unlimited,
      balance: balance.map(Int64.init),
      endsAtMs: endsAt.map { Int64(($0.timeIntervalSince1970 * 1_000).rounded()) }
    )
  }
}

private extension WebClaimContext {
  var pigeon: PWebClaimContext {
    PWebClaimContext(
      experienceId: experienceId,
      productId: productId,
      returnScreen: returnScreen,
      quizAnswers: Dictionary(uniqueKeysWithValues: quizAnswers.map { (Optional($0.key), Optional($0.value.bridgeValue)) }),
      attribution: Dictionary(uniqueKeysWithValues: attribution.map { (Optional($0.key), Optional($0.value)) }),
      values: Dictionary(uniqueKeysWithValues: values.map { (Optional($0.key), Optional($0.value.bridgeValue)) })
    )
  }
}

private extension WebClaimRedemptionResult {
  var pigeon: PWebClaimRedemptionResult {
    PWebClaimRedemptionResult(
      status: status,
      outcome: outcome,
      kind: kind,
      personId: personId,
      verifiedEmail: verifiedEmail,
      stripeCustomerId: stripeCustomerId,
      entitlements: Dictionary(uniqueKeysWithValues: entitlements.map { (Optional($0.key), Optional($0.value)) }),
      features: Dictionary(uniqueKeysWithValues: features.map { (Optional($0.key), Optional($0.value.pigeon)) }),
      customerPropertiesJson: customerProperties.isEmpty ? nil : encodeOptionalWebJSONObject(customerProperties),
      webContext: webContext?.pigeon,
      authoredExperienceId: authoredExperienceId,
      returnRoute: returnRoute,
      returnParams: returnParams.map {
        Dictionary(uniqueKeysWithValues: $0.map { (Optional($0.key), Optional($0.value)) })
      },
      returnMode: returnMode?.rawValue,
      persistedStateJson: encodeOptionalWebJSONObject(persistedState),
      sessionId: sessionId,
      cancelled: cancelled
    )
  }
}

private extension WebSession {
  var pigeon: PWebSession {
    PWebSession(
      sessionId: sessionId,
      sessionUrl: sessionUrl.absoluteString,
      expiresAtMs: Int64((expiresAt.timeIntervalSince1970 * 1_000).rounded()),
      precreatedStripeSessionId: precreatedStripeSessionId
    )
  }
}

private extension WebSessionStatus {
  var pigeon: PWebSessionStatus {
    PWebSessionStatus(
      sessionId: sessionId,
      status: status.rawValue,
      authoredExperienceId: authoredExperienceId,
      targetRoute: targetRoute,
      returnRoute: returnRoute,
      returnParams: returnParams.map {
        Dictionary(uniqueKeysWithValues: $0.map { (Optional($0.key), Optional($0.value)) })
      },
      returnMode: returnMode?.rawValue,
      persistedStateJson: encodeOptionalWebJSONObject(persistedState),
      claimToken: claimToken,
      completedAtMs: completedAt.map { Int64(($0.timeIntervalSince1970 * 1_000).rounded()) },
      expiresAtMs: Int64((expiresAt.timeIntervalSince1970 * 1_000).rounded())
    )
  }
}

private extension FeatureAccess {
  var pigeon: PFeatureAccess {
    PFeatureAccess(
      featureId: featureId,
      allowed: allowed,
      isMetered: isMetered,
      unlimited: unlimited,
      balance: balance.map(Int64.init),
      endsAtMs: ends.map { Int64(($0.timeIntervalSince1970 * 1_000).rounded()) },
      staleAtMs: staleAt.map { Int64(($0.timeIntervalSince1970 * 1_000).rounded()) }
    )
  }
}

private extension SpendResult {
  var pigeon: PSpendResult {
    PSpendResult(
      featureId: featureId,
      operation: operation,
      amount: Int64(amount),
      spent: spent,
      reason: reason,
      balance: Int64(balance),
      unlimited: unlimited
    )
  }
}

private extension AppActionValue {
  var bridgeValue: Any {
    switch self {
    case .string(let value): value
    case .int(let value): value
    case .double(let value): value
    case .bool(let value): value
    }
  }
}

private enum FlutterCommerceRequest {
  case purchase(PPurchaseRequest)
  case restore(PRestoreRequest)
}

private final class FlutterPurchaseDelegateBridge: NuxiePurchaseDelegate, @unchecked Sendable {
  private let emit: (FlutterCommerceRequest) -> Void
  private let timeoutSeconds: TimeInterval
  private let lock = NSLock()
  private var purchases: [String: CheckedContinuation<PurchaseResult, Never>] = [:]
  private var restores: [String: CheckedContinuation<RestoreResult, Never>] = [:]

  init(
    timeoutSeconds: TimeInterval = 120,
    emit: @escaping (FlutterCommerceRequest) -> Void
  ) {
    self.timeoutSeconds = timeoutSeconds
    self.emit = emit
  }

  func purchase(product: StoreProduct) async -> PurchaseResult {
    let requestId = UUID().uuidString
    let request = PPurchaseRequest(
      requestId: requestId,
      platform: "ios",
      productId: product.productId,
      storeProductId: product.storeProductId,
      basePlanId: nil,
      purchaseOptionId: nil,
      offerId: nil,
      placementId: product.placementId,
      displayName: product.name,
      description: product.description,
      productType: product.productType.rawValue,
      period: product.period?.rawValue,
      periodCount: product.periodCount.map(Int64.init),
      introductoryTerms: product.introductoryTerms.map { terms in
        PIntroductoryTerms(
          price: terms.price,
          period: terms.period.rawValue,
          periodCount: Int64(terms.periodCount),
          cycles: Int64(terms.cycles),
          paymentMode: terms.paymentMode.rawValue,
          displayDuration: terms.trialPeriodText
        )
      },
      displayPrice: product.price,
      eligibilityJws: product.introductoryOfferEligibilityJWS,
      billingPlan: product.billingPlan.rawValue,
      timestampMs: Int64(Date().timeIntervalSince1970 * 1_000)
    )
    return await withCheckedContinuation { continuation in
      lock.withLock { purchases[requestId] = continuation }
      emit(.purchase(request))
      schedulePurchaseTimeout(requestId)
    }
  }

  func restorePurchases() async -> RestoreResult {
    let requestId = UUID().uuidString
    let request = PRestoreRequest(
      requestId: requestId,
      platform: "ios",
      timestampMs: Int64(Date().timeIntervalSince1970 * 1_000)
    )
    return await withCheckedContinuation { continuation in
      lock.withLock { restores[requestId] = continuation }
      emit(.restore(request))
      scheduleRestoreTimeout(requestId)
    }
  }

  func completePurchase(requestId: String, result: PPurchaseResult) {
    let continuation = lock.withLock { purchases.removeValue(forKey: requestId) }
    let outcome: PurchaseResult = switch result.type?.lowercased() {
    case "purchased": .purchased
    case "cancelled": .cancelled
    case "pending": .pending
    default: .failed(error(result.message ?? "purchase_failed"))
    }
    continuation?.resume(returning: outcome)
  }

  func completeRestore(requestId: String, result: PRestoreResult) {
    let continuation = lock.withLock { restores.removeValue(forKey: requestId) }
    let outcome: RestoreResult = switch result.type?.lowercased() {
    case "restored": .restored
    case "no_purchases": .noPurchases
    default: .failed(error(result.message ?? "restore_failed"))
    }
    continuation?.resume(returning: outcome)
  }

  func cancelPending(reason: String) {
    let pending = lock.withLock {
      let pending = (Array(purchases.values), Array(restores.values))
      purchases.removeAll()
      restores.removeAll()
      return pending
    }
    pending.0.forEach { $0.resume(returning: .failed(error(reason))) }
    pending.1.forEach { $0.resume(returning: .failed(error(reason))) }
  }

  private func schedulePurchaseTimeout(_ requestId: String) {
    Task { [weak self] in
      guard let self else { return }
      try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
      let continuation = self.lock.withLock { self.purchases.removeValue(forKey: requestId) }
      continuation?.resume(returning: .failed(self.error("purchase_timeout")))
    }
  }

  private func scheduleRestoreTimeout(_ requestId: String) {
    Task { [weak self] in
      guard let self else { return }
      try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
      let continuation = self.lock.withLock { self.restores.removeValue(forKey: requestId) }
      continuation?.resume(returning: .failed(self.error("restore_timeout")))
    }
  }

  private func error(_ message: String) -> Error {
    NSError(
      domain: "io.nuxie.flutter",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: message]
    )
  }
}
#endif
