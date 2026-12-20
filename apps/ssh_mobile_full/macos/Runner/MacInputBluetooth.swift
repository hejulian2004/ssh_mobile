// Desktop-only RFCOMM carrier. Rust owns authentication, ordering and input.
import Foundation
import IOBluetooth

final class MacInputBluetooth: NSObject, IOBluetoothRFCOMMChannelDelegate {
  private typealias Open = @convention(c) (UInt64, Bool) -> UInt64
  private typealias Read = @convention(c) (UInt64, UInt64, UnsafeMutableRawPointer, Int) -> Int32
  private typealias Write = @convention(c) (UInt64, UInt64, UnsafeRawPointer, Int) -> Bool
  private typealias Close = @convention(c) (UInt64, UInt64) -> Void
  private let owner: UInt64
  private let abi: MacInputSharingABI
  private let open: Open
  private let read: Read
  private let write: Write
  private let close: Close
  static let service = IOBluetoothSDPUUID(data: Data([
    0x17,0xba,0xa1,0x28,0xb2,0x12,0x42,0xc1,0x95,0x6d,0x8b,0xb3,0x63,0x50,0xf4,0xc6
  ]))
  private var record: IOBluetoothSDPServiceRecord?
  private var listener: IOBluetoothUserNotification?
  private var channel: IOBluetoothRFCOMMChannel?
  private var serial: UInt64 = 0
  private var deadline: TimeInterval = 0
  private var queries: [RadioQuery] = []
  private var failed = false
  private var writing = false
  private var writeDeadline: TimeInterval = 0
  private var offset = 0
  private var remaining = 0
  private let buffer = NSMutableData(length: 8192)!

  /// Register a temporary service only after the local user enables Bluetooth.
  init?(owner: UInt64, abi: MacInputSharingABI) {
    guard let o = dlsym(abi.library, "ssh_net_input_bt_open"),
      let r = dlsym(abi.library, "ssh_net_input_bt_read"),
      let w = dlsym(abi.library, "ssh_net_input_bt_write"),
      let c = dlsym(abi.library, "ssh_net_input_bt_close") else { return nil }
    self.owner = owner
    self.abi = abi
    open = unsafeBitCast(o, to: Open.self)
    read = unsafeBitCast(r, to: Read.self)
    write = unsafeBitCast(w, to: Write.self)
    close = unsafeBitCast(c, to: Close.self)
    super.init()
    listen()
  }

  /// Publish only the service UUID and channel. The OS chooses the channel.
  private func listen() {
    guard record == nil else { return }
    let port = ["DataElementType": 1, "DataElementSize": 1, "DataElementValue": 0]
    let protocols: [[Any]] = [[IOBluetoothSDPUUID(uuid16: 0x0100)!],
                              [IOBluetoothSDPUUID(uuid16: 0x0003)!, port]]
    record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: [
      "0001 - ServiceClassIDList": [Self.service],
      "0004 - ProtocolDescriptorList": protocols,
      "0100 - ServiceName": "SSH Mobile Input"
    ])
    var id: BluetoothRFCOMMChannelID = 0
    guard record?.getRFCOMMChannelID(&id) == kIOReturnSuccess, id != 0 else {
      record?.remove()
      record = nil
      return
    }
    listener = IOBluetoothRFCOMMChannel.register(forChannelOpenNotifications: self,
      selector: #selector(incoming(_:channel:)), withChannelID: id,
      direction: kIOBluetoothUserNotificationChannelDirectionIncoming)
  }

  /// Discovery is pending only while the underlying desktop has no link.
  var status: Int32 {
    let current = abi.status(owner)
    if current != 1 && current != -2 { return current }
    if deadline != 0 { return 2 }
    return failed ? -2 : current
  }

  /// Limit service discovery to paired computers. No device ID is persisted.
  func start() -> Bool {
    guard status == 1 || status == -2 else { return false }
    end()
    listen()
    let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
      .filter { $0.deviceClassMajor == kBluetoothDeviceClassMajorComputer || $0.deviceClassMajor == 0 }
    deadline = ProcessInfo.processInfo.systemUptime + 6
    for device in devices.prefix(8) {
      let query = RadioQuery(self)
      queries.append(query)
      if device.performSDPQuery(query, uuids: [Self.service]) != kIOReturnSuccess {
        queries.removeAll { $0 === query }
      }
    }
    if queries.isEmpty && channel == nil { cancelSearch(); return false }
    return true
  }

  /// Discard callbacks from previous scans and connect to the matching service.
  fileprivate func found(_ query: RadioQuery, device: IOBluetoothDevice, success: Bool) {
    guard queries.contains(where: { $0 === query }), channel == nil else { return }
    queries.removeAll { $0 === query }
    var id: BluetoothRFCOMMChannelID = 0
    if success, device.isPaired(),
       device.getServiceRecord(for: Self.service)?.getRFCOMMChannelID(&id) == kIOReturnSuccess,
       id > 0, device.openRFCOMMChannelAsync(&channel, withChannelID: id, delegate: self) == kIOReturnSuccess {
      queries.removeAll()
      return
    }
    if queries.isEmpty { fail() }
  }

  /// Accept only a paired computer on the exact active listener.
  @objc private func incoming(_ token: IOBluetoothUserNotification, channel socket: IOBluetoothRFCOMMChannel) {
    guard token === listener, socket.isIncoming(), socket.getDevice()?.isPaired() == true,
      channel == nil, socket.setDelegate(self) == kIOReturnSuccess else {
      socket.close()
      return
    }
    channel = socket
    connect(false)
  }

  /// A physical connection is provisional until Rust validates both identities.
  private func connect(_ outgoing: Bool) {
    cancelSearch()
    serial = open(owner, outgoing)
    if serial == 0 { fail() }
  }

  /// Ignore a late completion from a timed-out socket.
  func rfcommChannelOpenComplete(_ socket: IOBluetoothRFCOMMChannel!, status result: IOReturn) {
    guard socket === channel, serial == 0 else { return }
    if result == kIOReturnSuccess { connect(true) } else { fail() }
  }

  /// Forward encrypted input directly without a Dart event dispatch.
  func rfcommChannelData(_ socket: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
    guard socket === channel, serial != 0 else { return }
    if !write(owner, serial, data, length) { fail() }
  }

  /// Fit one write into the radio's negotiated MTU.
  static func chunk(remaining: Int, mtu: Int) -> Int {
    guard (1...8192).contains(remaining), mtu > 0 else { return 0 }
    return min(remaining, mtu)
  }

  /// Drain currently ready records; a write completion immediately resumes work.
  func pump() {
    if deadline != 0 && (ProcessInfo.processInfo.systemUptime >= deadline || abi.status(owner) >= 2) {
      fail()
      return
    }
    if writing && ProcessInfo.processInfo.systemUptime >= writeDeadline { fail(); return }
    guard let socket = channel, serial != 0, !writing else { return }
    if remaining == 0 {
      remaining = Int(read(owner, serial, buffer.mutableBytes, buffer.length))
      offset = 0
      if remaining == 0 { return }
    }
    let count = Self.chunk(remaining: remaining, mtu: Int(socket.getMTU()))
    guard count > 0 else { fail(); return }
    let pointer = buffer.mutableBytes.advanced(by: offset)
    offset += count
    remaining -= count
    writeDeadline = ProcessInfo.processInfo.systemUptime + 0.12
    writing = true
    if socket.writeAsync(pointer, length: UInt16(count), refcon: nil) != kIOReturnSuccess { fail() }
  }

  /// Retain the send buffer until the OS has consumed its current fragment.
  func rfcommChannelWriteComplete(_ socket: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status result: IOReturn) {
    guard socket === channel else { return }
    writing = false
    if result == kIOReturnSuccess { pump() } else { fail() }
  }

  /// Restore local input synchronously on radio loss.
  func rfcommChannelClosed(_ socket: IOBluetoothRFCOMMChannel!) {
    if socket === channel { fail() }
  }

  /// End an unsuccessful attempt and allow the coordinator to try LAN.
  private func fail() { end(); failed = true }

  /// Invalidate asynchronous queries on a new intent.
  func cancelSearch() {
    queries.removeAll()
    deadline = 0
    failed = false
  }

  /// Drop only this channel. Other Bluetooth services remain untouched.
  func end() {
    cancelSearch()
    let socket = channel
    channel = nil
    if serial != 0 { close(owner, serial); serial = 0 }
    socket?.setDelegate(nil)
    socket?.close()
    writing = false
    remaining = 0
  }

  /// Release the listener before closing the final connection.
  func shutdown() {
    listener?.unregister()
    listener = nil
    record?.remove()
    record = nil
    end()
  }
}

/// Identity of one pending system service discovery callback.
private final class RadioQuery: NSObject {
  private weak var radio: MacInputBluetooth?
  /// Borrow the current adapter until discovery returns.
  init(_ radio: MacInputBluetooth) { self.radio = radio }
  /// Deliver only the service result, without exporting system identifiers.
  @objc func sdpQueryComplete(_ device: IOBluetoothDevice, status: IOReturn) {
    radio?.found(self, device: device, success: status == kIOReturnSuccess)
  }
}
