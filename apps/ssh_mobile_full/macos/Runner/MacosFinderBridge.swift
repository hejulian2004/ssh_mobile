import AppKit
import FileProvider
import FlutterMacOS
import Foundation

/// App Shell bridge for macOS Finder SFTP File Provider domain lifecycle.
final class MacosFinderBridge: NSObject {
  static let channelName = "ssh_mobile/macos_finder"

  private let store: FinderAuthorizationStore
  private let io = DispatchQueue(label: "ssh-mobile.macos-finder-bridge")

  private override init() {
    self.store = FinderAuthorizationStore(
      directory: FinderAuthorizationStore.defaultDirectory(),
      credentials: KeychainFinderCredentialStore()
    )
    super.init()
  }

  static func register(messenger: FlutterBinaryMessenger) {
    MacosFinderBridge().attach(messenger: messenger)
  }

  private func attach(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
      .setMethodCallHandler { [self] call, result in
        handle(call, result: result)
      }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(true)
    case "listLocations":
      io.async { [store] in
        let items = store.allActive().map(Self.serialize)
        DispatchQueue.main.async { result(items) }
      }
    case "addLocation":
      guard let args = call.arguments as? [String: Any] else {
        fail(.invalidRequest, result: result)
        return
      }
      addLocation(args, result: result)
    case "openInFinder":
      guard let serverId = call.arguments as? String, !serverId.isEmpty else {
        fail(.invalidRequest, result: result)
        return
      }
      openInFinder(serverId: serverId, result: result)
    case "refreshLocation":
      guard let serverId = call.arguments as? String, !serverId.isEmpty else {
        fail(.invalidRequest, result: result)
        return
      }
      refreshLocation(serverId: serverId, result: result)
    case "removeLocation", "revokeServer":
      guard let serverId = call.arguments as? String, !serverId.isEmpty else {
        fail(.invalidRequest, result: result)
        return
      }
      revokeServer(serverId: serverId, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func addLocation(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let serverId = args["serverId"] as? String,
          let displayName = args["displayName"] as? String,
          let host = args["host"] as? String,
          let port = args["port"] as? Int,
          let username = args["username"] as? String,
          let authRaw = args["authMethod"] as? String,
          let authMethod = FinderAuthMethod(rawValue: authRaw),
          let rootPath = args["rootPath"] as? String,
          let hostKeyAlgorithm = args["hostKeyAlgorithm"] as? String,
          let hostKeyFingerprint = args["hostKeyFingerprint"] as? String
    else {
      fail(.invalidRequest, result: result)
      return
    }
    let credential = FinderCredential(
      password: args["password"] as? String,
      privateKey: args["privateKey"] as? String
    )
    io.async { [self] in
      do {
        let outcome = try store.authorize(
          serverId: serverId,
          displayName: displayName,
          host: host,
          port: port,
          username: username,
          authMethod: authMethod,
          rootPath: rootPath,
          hostKeyAlgorithm: hostKeyAlgorithm,
          hostKeyFingerprint: hostKeyFingerprint,
          credential: credential
        )
        if let previousId = outcome.replacedDomainId {
          let prevDomain = NSFileProviderDomain(
            identifier: NSFileProviderDomainIdentifier(previousId),
            displayName: displayName
          )
          NSFileProviderManager.remove(prevDomain, mode: .removeAll) { _, _ in }
        }
        let domain = NSFileProviderDomain(
          identifier: NSFileProviderDomainIdentifier(outcome.authorization.domainId),
          displayName: outcome.authorization.displayName
        )
        NSFileProviderManager.add(domain) { [self] error in
          if error != nil {
            _ = try? store.revoke(domainId: outcome.authorization.domainId)
            DispatchQueue.main.async {
              self.fail(.unavailable, result: result)
            }
            return
          }
          DispatchQueue.main.async {
            result(Self.serialize(outcome.authorization))
          }
        }
      } catch let error as FinderSftpError {
        DispatchQueue.main.async { self.fail(error, result: result) }
      } catch {
        DispatchQueue.main.async { self.fail(.ioFailed, result: result) }
      }
    }
  }

  private func openInFinder(serverId: String, result: @escaping FlutterResult) {
    io.async { [self] in
      guard let auth = store.authorization(forServer: serverId) else {
        DispatchQueue.main.async { self.fail(.notFound, result: result) }
        return
      }
      let domain = NSFileProviderDomain(
        identifier: NSFileProviderDomainIdentifier(auth.domainId),
        displayName: auth.displayName
      )
      guard let manager = NSFileProviderManager(for: domain) else {
        DispatchQueue.main.async { self.fail(.unavailable, result: result) }
        return
      }
      manager.getUserVisibleURL(for: .rootContainer) { url, error in
        DispatchQueue.main.async {
          if let url = url, error == nil {
            NSWorkspace.shared.open(url)
            result(true)
          } else {
            self.fail(.unavailable, result: result)
          }
        }
      }
    }
  }

  private func refreshLocation(serverId: String, result: @escaping FlutterResult) {
    io.async { [self] in
      guard let auth = store.authorization(forServer: serverId) else {
        DispatchQueue.main.async { self.fail(.notFound, result: result) }
        return
      }
      let domain = NSFileProviderDomain(
        identifier: NSFileProviderDomainIdentifier(auth.domainId),
        displayName: auth.displayName
      )
      guard let manager = NSFileProviderManager(for: domain) else {
        DispatchQueue.main.async { self.fail(.unavailable, result: result) }
        return
      }
      manager.signalEnumerator(for: .rootContainer) { error in
        DispatchQueue.main.async {
          if error == nil {
            result(true)
          } else {
            self.fail(.unavailable, result: result)
          }
        }
      }
    }
  }

  private func revokeServer(serverId: String, result: @escaping FlutterResult) {
    io.async { [self] in
      let removedIds = (try? store.revokeAll(forServer: serverId)) ?? []
      if removedIds.isEmpty {
        DispatchQueue.main.async { result(true) }
        return
      }
      let group = DispatchGroup()
      for id in removedIds {
        group.enter()
        let domain = NSFileProviderDomain(
          identifier: NSFileProviderDomainIdentifier(id),
          displayName: id
        )
        NSFileProviderManager.remove(domain, mode: .removeAll) { _, _ in
          group.leave()
        }
      }
      group.notify(queue: .main) {
        result(true)
      }
    }
  }

  private func fail(_ error: FinderSftpError, result: FlutterResult) {
    result(FlutterError(code: error.rawValue, message: nil, details: nil))
  }

  private static func serialize(_ auth: FinderAuthorization) -> [String: Any] {
    [
      "domainId": auth.domainId,
      "serverId": auth.serverId,
      "displayName": auth.displayName,
      "rootPath": auth.rootPath,
      "connectionVersion": auth.connectionVersion,
      "readOnly": true,
    ]
  }
}
