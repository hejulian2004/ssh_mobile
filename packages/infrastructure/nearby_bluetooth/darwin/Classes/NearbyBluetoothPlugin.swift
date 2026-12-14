// Foreground CoreBluetooth service discovery shared by iOS and macOS.
import CoreBluetooth
#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

public final class NearbyBluetoothPlugin: NSObject, FlutterPlugin {
    private var session: Radio?
    private let channel: FlutterMethodChannel

    /// Bind the channel only. Creating managers here would prompt at startup.
    public static func register(with registrar: FlutterPluginRegistrar) {
        #if os(iOS)
        let messenger = registrar.messenger()
        #else
        let messenger = registrar.messenger
        #endif
        let channel = FlutterMethodChannel(name: "ssh_mobile/nearby", binaryMessenger: messenger)
        registrar.addMethodCallDelegate(NearbyBluetoothPlugin(channel), channel: channel)
    }

    /// Keep callbacks local to this Flutter engine.
    private init(_ channel: FlutterMethodChannel) { self.channel = channel }

    /// Stops from a previous request cannot revoke a replacement session.
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any], let id = args["generation"] as? Int else {
            result(FlutterMethodNotImplemented)
            return
        }
        if call.method == "stop" {
            if session?.id == id { session?.stop(); session = nil }
            result(nil)
        } else if call.method == "start", let bytes = args["value"] as? FlutterStandardTypedData,
                  (1...512).contains(bytes.data.count) {
            session?.stop()
            session = Radio(id, bytes.data, channel)
            result(nil)
        } else { result(FlutterMethodNotImplemented) }
    }

    /// Tear down radio work on engine removal.
    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        session?.stop()
        session = nil
    }
}

/// Each generation has separate delegates, handles and timers.
private final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate, CBPeripheralDelegate {
    let id: Int
    private let value: Data
    private let channel: FlutterMethodChannel
    private let service = CBUUID(string: "343654ca-f0a9-49fd-90ab-4bd98149aa21")
    private let descriptor = CBUUID(string: "343654ca-f0a9-49fd-90ab-4bd98149aa22")
    private var central: CBCentralManager!
    private var publisher: CBPeripheralManager!
    private var readers = [UUID: CBPeripheral]()
    private var cooldown = [UUID: Date]()
    private var active = true
    private var refresh: Timer?

    /// Both roles are requested only while the user is visible.
    init(_ id: Int, _ value: Data, _ channel: FlutterMethodChannel) {
        self.id = id
        self.value = value
        self.channel = channel
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        publisher = CBPeripheralManager(delegate: self, queue: nil)
    }

    /// Drop stale observations and avoid retaining the peripheral after a read.
    func stop() {
        guard active else { return }
        active = false
        refresh?.invalidate()
        if central.state == .poweredOn {
            central.stopScan()
            for peer in readers.values { central.cancelPeripheralConnection(peer) }
        }
        readers.removeAll()
        if publisher.state == .poweredOn {
            publisher.stopAdvertising()
            publisher.removeAllServices()
        }
    }

    /// Map radio state without exposing device details.
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard active else { return }
        switch central.state {
        case .poweredOn:
            scan()
            refresh?.invalidate()
            // macOS can coalesce duplicate discoveries even in the foreground.
            refresh = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
                self?.scan()
            }
        case .unauthorized: fail("denied")
        case .poweredOff: fail("disabled")
        case .unsupported: fail("unsupported")
        case .resetting: fail("unavailable")
        default: break
        }
    }

    /// Scan only for this service and refresh bounded sightings.
    private func scan() {
        guard active, central.state == .poweredOn else { return }
        central.stopScan()
        central.scanForPeripherals(withServices: [service], options: nil)
    }

    /// Notify Flutter and release both managers immediately.
    private func fail(_ code: String) {
        channel.invokeMethod("error", arguments: ["generation": id, "value": code])
        stop()
    }

    /// A static read-only characteristic lets CoreBluetooth handle long reads.
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard active, peripheral.state == .poweredOn else { return }
        let record = CBMutableService(type: service, primary: true)
        record.characteristics = [CBMutableCharacteristic(type: descriptor, properties: .read,
                                                         value: value, permissions: .readable)]
        peripheral.add(record)
    }

    /// Publish just the service UUID. Scanning still works if publication fails.
    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd record: CBService, error: Error?) {
        guard active, error == nil else { return }
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service]])
    }

    /// Limit parallel reads and release devices which never answer.
    func centralManager(_ central: CBCentralManager, didDiscover peer: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard active, readers.count < 4, readers[peer.identifier] == nil else { return }
        let now = Date()
        cooldown = cooldown.filter { $0.value > now }
        guard cooldown.count < 32, cooldown[peer.identifier] == nil else { return }
        cooldown[peer.identifier] = now.addingTimeInterval(8)
        readers[peer.identifier] = peer
        peer.delegate = self
        central.connect(peer)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak peer] in
            if let peer = peer { self?.finish(peer) }
        }
    }

    /// Discover only the application service.
    func centralManager(_ central: CBCentralManager, didConnect peer: CBPeripheral) {
        guard active, readers[peer.identifier] === peer else { return }
        peer.discoverServices([service])
    }

    /// Subscribe to no notifications and request no unrelated services.
    func peripheral(_ peer: CBPeripheral, didDiscoverServices error: Error?) {
        guard active, readers[peer.identifier] === peer else { return }
        guard error == nil, let record = peer.services?.first(where: { $0.uuid == service }) else {
            return finish(peer)
        }
        peer.discoverCharacteristics([descriptor], for: record)
    }

    /// Read the bounded descriptor once.
    func peripheral(_ peer: CBPeripheral, didDiscoverCharacteristicsFor record: CBService, error: Error?) {
        guard active, readers[peer.identifier] === peer else { return }
        guard error == nil, let field = record.characteristics?.first(where: { $0.uuid == descriptor }) else {
            return finish(peer)
        }
        peer.readValue(for: field)
    }

    /// Only complete reads reach the untrusted descriptor parser.
    func peripheral(_ peer: CBPeripheral, didUpdateValueFor field: CBCharacteristic, error: Error?) {
        guard active, readers[peer.identifier] === peer else { return }
        defer { finish(peer) }
        guard error == nil, field.uuid == descriptor, let data = field.value,
              (1...512).contains(data.count) else { return }
        channel.invokeMethod("found", arguments: ["generation": id, "value": FlutterStandardTypedData(bytes: data)])
    }

    /// Close only the connection belonging to the current read.
    private func finish(_ peer: CBPeripheral) {
        if readers.removeValue(forKey: peer.identifier) != nil {
            peer.delegate = nil
            central.cancelPeripheralConnection(peer)
        }
    }
}
