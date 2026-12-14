import Darwin
import FlutterMacOS
import Foundation
import Network

/// macOS `Network.framework` (`NWConnection`) bridge for direct physical-interface
/// TCP sockets that bypass local TUN/VPN (`utun*`) virtual interfaces.
final class MacosDirectSocketBridge: NSObject, FlutterStreamHandler {
  static let methodChannelName = "ssh_mobile/macos_direct_socket"
  static let eventChannelName = "ssh_mobile/macos_direct_socket_events"

  private let queue = DispatchQueue(label: "ssh-mobile.macos-direct-socket")
  private let pathMonitor = NWPathMonitor()
  private var latestPath: NWPath?
  private var connections: [String: NWConnection] = [:]
  private var eventSink: FlutterEventSink?

  private override init() {
    super.init()
    pathMonitor.pathUpdateHandler = { [weak self] path in
      self?.latestPath = path
    }
    pathMonitor.start(queue: queue)
  }

  deinit {
    pathMonitor.cancel()
  }

  static func register(messenger: FlutterBinaryMessenger) {
    let bridge = MacosDirectSocketBridge()
    FlutterMethodChannel(name: methodChannelName, binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        bridge.handle(call, result: result)
      }
    FlutterEventChannel(name: eventChannelName, binaryMessenger: messenger)
      .setStreamHandler(bridge)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    queue.async { [weak self] in
      self?.eventSink = events
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    queue.async { [weak self] in
      self?.eventSink = nil
    }
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "listInterfaces":
      queue.async { [weak self] in
        guard let self = self else { return }
        let items = self.collectPhysicalInterfaces()
        DispatchQueue.main.async { result(items) }
      }
    case "open":
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "INVALID_REQUEST", message: nil, details: nil))
        return
      }
      openConnection(args, result: result)
    case "send":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String,
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(FlutterError(code: "INVALID_REQUEST", message: nil, details: nil))
        return
      }
      sendData(id: id, data: typed.data, result: result)
    case "close":
      guard let id = call.arguments as? String else {
        result(nil)
        return
      }
      closeConnection(id: id, force: false, result: result)
    case "destroy":
      guard let id = call.arguments as? String else {
        result(nil)
        return
      }
      closeConnection(id: id, force: true, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func openConnection(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let host = args["host"] as? String, !host.isEmpty,
          let portInt = args["port"] as? Int, portInt > 0, portInt <= 65535,
          let nwPort = NWEndpoint.Port(rawValue: UInt16(portInt)),
          let mode = args["mode"] as? String
    else {
      result(FlutterError(code: "INVALID_REQUEST", message: nil, details: nil))
      return
    }
    let interfaceName = args["interfaceName"] as? String
    let timeoutMs = max(1000, min(60_000, (args["timeoutMs"] as? Int) ?? 12_000))

    queue.async { [weak self] in
      guard let self = self else { return }
      let parameters = NWParameters.tcp
      if mode == "direct_physical" {
        parameters.prohibitedInterfaceTypes = [.other]
      } else if mode == "specific_interface" {
        guard let targetName = interfaceName, !targetName.isEmpty,
              let matched = self.latestPath?.availableInterfaces.first(where: { $0.name == targetName })
        else {
          DispatchQueue.main.async {
            result(FlutterError(code: "INTERFACE_UNAVAILABLE", message: nil, details: nil))
          }
          return
        }
        parameters.requiredInterface = matched
      }

      let connection = NWConnection(
        host: NWEndpoint.Host(host),
        port: nwPort,
        using: parameters
      )
      let socketId = UUID().uuidString
      var settled = false
      let timeoutWork = DispatchWorkItem { [weak self] in
        guard !settled else { return }
        settled = true
        connection.forceCancel()
        self?.connections.removeValue(forKey: socketId)
        DispatchQueue.main.async {
          result(FlutterError(code: "TIMEOUT", message: nil, details: nil))
        }
      }
      self.queue.asyncAfter(
        deadline: .now() + .milliseconds(timeoutMs),
        execute: timeoutWork
      )

      connection.stateUpdateHandler = { [weak self] state in
        guard let self = self else { return }
        switch state {
        case .ready:
          if !settled {
            settled = true
            timeoutWork.cancel()
            self.connections[socketId] = connection
            self.receiveLoop(socketId: socketId, connection: connection)
            DispatchQueue.main.async { result(socketId) }
          }
        case .failed:
          if !settled {
            settled = true
            timeoutWork.cancel()
            connection.cancel()
            DispatchQueue.main.async {
              result(FlutterError(code: "CONNECT_FAILED", message: nil, details: nil))
            }
          } else {
            self.connections.removeValue(forKey: socketId)
            self.emit(["id": socketId, "event": "error", "code": "IO_ERROR"])
          }
        case .cancelled:
          if !settled {
            settled = true
            timeoutWork.cancel()
            DispatchQueue.main.async {
              result(FlutterError(code: "CONNECT_FAILED", message: nil, details: nil))
            }
          } else {
            self.connections.removeValue(forKey: socketId)
            self.emit(["id": socketId, "event": "closed"])
          }
        default:
          break
        }
      }
      connection.start(queue: self.queue)
    }
  }

  private func receiveLoop(socketId: String, connection: NWConnection) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
      guard let self = self else { return }
      if let data = data, !data.isEmpty {
        self.emit([
          "id": socketId,
          "event": "data",
          "bytes": FlutterStandardTypedData(bytes: data),
        ])
      }
      if isComplete {
        self.connections.removeValue(forKey: socketId)
        connection.cancel()
        self.emit(["id": socketId, "event": "closed"])
        return
      }
      if error != nil {
        self.connections.removeValue(forKey: socketId)
        connection.cancel()
        self.emit(["id": socketId, "event": "error", "code": "IO_ERROR"])
        return
      }
      self.receiveLoop(socketId: socketId, connection: connection)
    }
  }

  private func sendData(id: String, data: Data, result: @escaping FlutterResult) {
    queue.async { [weak self] in
      guard let connection = self?.connections[id] else {
        DispatchQueue.main.async {
          result(FlutterError(code: "SOCKET_CLOSED", message: nil, details: nil))
        }
        return
      }
      connection.send(content: data, completion: .contentProcessed { error in
        DispatchQueue.main.async {
          if error != nil {
            result(FlutterError(code: "SEND_FAILED", message: nil, details: nil))
          } else {
            result(nil)
          }
        }
      })
    }
  }

  private func closeConnection(id: String, force: Bool, result: @escaping FlutterResult) {
    queue.async { [weak self] in
      guard let self = self else { return }
      if let connection = self.connections.removeValue(forKey: id) {
        if force {
          connection.forceCancel()
        } else {
          connection.cancel()
        }
      }
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func emit(_ payload: [String: Any]) {
    let sink = eventSink
    DispatchQueue.main.async {
      sink?(payload)
    }
  }

  private func collectPhysicalInterfaces() -> [[String: Any]] {
    let addressesByName = Self.interfaceAddresses()
    var result: [[String: Any]] = []
    var seen: Set<String> = []
    if let path = latestPath {
      for iface in path.availableInterfaces {
        guard !Self.isVirtualInterfaceName(iface.name), !seen.contains(iface.name) else {
          continue
        }
        seen.insert(iface.name)
        result.append([
          "name": iface.name,
          "type": Self.interfaceTypeLabel(iface.type),
          "addresses": addressesByName[iface.name] ?? [],
        ])
      }
    }
    for (name, addrs) in addressesByName where !seen.contains(name) && !Self.isVirtualInterfaceName(name) {
      seen.insert(name)
      result.append([
        "name": name,
        "type": "other",
        "addresses": addrs,
      ])
    }
    return result.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
  }

  private static func interfaceTypeLabel(_ type: NWInterface.InterfaceType) -> String {
    switch type {
    case .wifi: return "wifi"
    case .wiredEthernet: return "wired"
    case .cellular: return "cellular"
    default: return "other"
    }
  }

  private static func isVirtualInterfaceName(_ name: String) -> Bool {
    let lower = name.lowercased()
    let prefixes = ["lo", "utun", "tun", "tap", "ppp", "awdl", "llw", "bridge", "anpi", "ap", "gif", "stf"]
    return prefixes.contains { lower.hasPrefix($0) }
  }

  private static func interfaceAddresses() -> [String: [String]] {
    var map: [String: [String]] = [:]
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return map }
    defer { freeifaddrs(first) }
    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let entry = cursor {
      let flags = Int32(entry.pointee.ifa_flags)
      let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
      if isUp, let addr = entry.pointee.ifa_addr {
        let family = addr.pointee.sa_family
        if family == UInt8(AF_INET) || family == UInt8(AF_INET6) {
          let name = String(cString: entry.pointee.ifa_name)
          var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
          if getnameinfo(
            addr,
            socklen_t(addr.pointee.sa_len),
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST
          ) == 0 {
            let ip = String(cString: host)
            if !ip.hasPrefix("fe80:") {
              map[name, default: []].append(ip)
            }
          }
        }
      }
      cursor = entry.pointee.ifa_next
    }
    return map
  }
}
