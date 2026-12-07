import SwiftUI
import MapKit
import IOKit

@main
struct LocationApp: App {
    var body: some Scene {
        WindowGroup("Earth Hopper") {
            LocationView()
                .frame(minWidth: 720, minHeight: 540)
        }
    }
}

struct LocationView: View {
    @State() private var devices: [ConnectedDevice] = []
    @State() private var deviceID: String?
    @State() private var deviceStatus = "正在检测设备…"
    @State() private var latitude = "23.129100"
    @State() private var longitude = "113.264400"
    @State() private var position = MapCameraPosition.region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.129100, longitude: 113.264400),
        latitudinalMeters: 2500,
        longitudinalMeters: 2500
    ))
    @State() private var status = ""
    @State() private var running = false
    @State() private var convertGCJ = true
    @State() private var preparation: Preparation?
    @State() private var progress = ""

    private struct Preparation {
        let id = UUID()
        let device: String
        let task: Task<CommandResult, Never>
    }

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = Double(latitude.trimmingCharacters(in: .whitespaces)),
              let lon = Double(longitude.trimmingCharacters(in: .whitespaces)) else { return nil }
        let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(point) ? point : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MapReader { proxy in
                Map(position: $position) {
                    if let coordinate {
                        Marker("选定位置", coordinate: coordinate)
                    }
                }
                .mapControls { MapCompass(); MapScaleView() }
                .gesture(SpatialTapGesture().onEnded { tap in
                    guard let point = proxy.convert(tap.location, from: .local) else { return }
                    latitude = String(format: "%.8f", point.latitude)
                    longitude = String(format: "%.8f", point.longitude)
                })
                .clipShape(.rect(cornerRadius: 10))
            }

            HStack {
                if devices.isEmpty {
                    Text(deviceStatus)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Picker("连接设备", selection: $deviceID) {
                        if deviceID == nil { Text("请选择设备").tag(String?.none) }
                        ForEach(devices) { device in
                        Text("\(device.kind) · \(device.linkType) · \(device.displayName)")
                            .tag(Optional(device.id))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(running)
                }
                TextField("纬度", text: $latitude)
                    .accessibilityLabel("纬度")
                    .frame(width: 125)
                TextField("经度", text: $longitude)
                    .accessibilityLabel("经度")
                    .frame(width: 125)
                Button("查看选点") {
                    guard let coordinate else { return }
                    withAnimation {
                        position = .region(MKCoordinateRegion(
                            center: coordinate, latitudinalMeters: 1400, longitudinalMeters: 1400
                        ))
                    }
                }
                .disabled(coordinate == nil)
            }

            HStack {
                Toggle("发送时将 GCJ‑02 转为 WGS‑84", isOn: $convertGCJ)
                Spacer()
                Button("恢复真实定位") { send(["clear"], success: "Xcode 已清除模拟定位。") }
                    .disabled(running || deviceID == nil)
                Button("应用模拟位置") {
                    guard let coordinate else { return }
                    let target = convertGCJ ? wgs84(from: coordinate) : coordinate
                    send(["coordinate", "--latitude=\(target.latitude)", "--longitude=\(target.longitude)"],
                         success: "Xcode 命令执行成功。请在设备上核对当前位置。",
                         request: String(format: "发送给 Xcode 的坐标（纬度，经度）：%.8f, %.8f",
                                         target.latitude, target.longitude))
                }
                .buttonStyle(.borderedProminent)
                .disabled(running || coordinate == nil || deviceID == nil)
            }

            if !progress.isEmpty {
                ProgressView(progress)
                    .controlSize(.small)
            }
            if !status.isEmpty {
                ScrollView {
                    Text(status).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 80)
            }
        }
        .padding(16)
        .onChange(of: deviceID) { _, target in
            preparation = nil
            if !running { prepareInBackground(target) }
        }
        .task {
            while !Task.isCancelled {
                await refreshDevices()
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
        }
    }

    private func refreshDevices() async {
        let discovered = await Task.detached { try? ConnectedDevice.discover() }.value
        guard !Task.isCancelled else { return }
        devices = discovered ?? []
        if devices.count == 1 {
            deviceID = devices.first?.id
        } else if !devices.contains(where: { $0.id == deviceID }) {
            deviceID = nil
        }
        deviceStatus = discovered == nil
            ? "Xcode 设备检测失败，正在重试…"
            : "未发现可用设备。请先通过 USB 配对，再连接同一 Wi-Fi 网络。"
    }

    private func prepareInBackground(_ target: String?) {
        guard let target else {
            progress = ""
            return
        }
        let pending = prepare(target)
        Task {
            let result = await pending.task.value
            guard preparation?.id == pending.id, deviceID == target, !running else { return }
            progress = ""
            if !result.succeeded {
                status = "Xcode 连接准备失败。点击定位时会自动重试。\n" + result.details
            }
        }
    }

    private func prepare(_ target: String) -> Preparation {
        if let preparation, preparation.device == target { return preparation }
        progress = "正在准备 Xcode 开发者连接…"
        let pending = Preparation(device: target, task: Task.detached {
            CommandResult.run(["device", "info", "ddiServices", "--auto-mount-ddis",
                               "--device", target, "--verbose", "--timeout", "30"])
        })
        preparation = pending
        return pending
    }

    private func send(_ operation: [String], success: String, request: String = "") {
        guard let target = deviceID else { return }
        running = true
        status = request

        Task {
            defer {
                running = false
                progress = ""
                if deviceID != target { prepareInBackground(deviceID) }
            }
            let first = await prepare(target).task.value
            guard deviceID == target else {
                status = "设备已切换，请对新设备重新操作。"
                return
            }
            var ready = first
            if !ready.succeeded {
                preparation = nil
                ready = await prepare(target).task.value
            }
            guard deviceID == target else {
                status = "设备已切换，请对新设备重新操作。"
                return
            }
            guard ready.succeeded else {
                preparation = nil
                status = "Xcode 无法准备开发者连接。请确认设备已解锁、配对并开启开发者模式。\n" + ready.details
                return
            }

            progress = "正在发送定位指令…"
            let result = await Task.detached {
                CommandResult.run(["device", "simulate", "location"] + operation
                    + ["--device", target, "--verbose", "--timeout", "30"])
            }.value
            if !result.succeeded { preparation = nil }
            let summary = result.succeeded ? success : "Xcode 定位命令失败（退出码 \(result.exitCode)）"
            status = [request, summary, result.details].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }
}

private struct CommandResult: Sendable {
    let exitCode: Int32
    let details: String
    var succeeded: Bool { exitCode == 0 }

    static func run(_ args: [String]) -> CommandResult {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["devicectl"] + args
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return CommandResult(exitCode: process.terminationStatus,
                                 details: String(decoding: data, as: UTF8.self)
                                    .trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return CommandResult(exitCode: -1, details: error.localizedDescription)
        }
    }
}

private struct ConnectedDevice: Decodable, Identifiable {
    struct Hardware: Decodable {
        let productType: String?
    }

    struct Properties: Decodable {
        let name: String?
    }

    struct Connection: Decodable {
        let pairingState: String?
        let tunnelState: String?
        let transportType: String?
    }

    struct Response: Decodable {
        struct Result: Decodable {
            let devices: [ConnectedDevice]
        }
        let result: Result
    }

    let identifier: String
    let hardwareProperties: Hardware?
    let deviceProperties: Properties?
    let connectionProperties: Connection?

    static func usbDevices() -> [ConnectedDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var devices: [ConnectedDevice] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            func property(_ key: String) -> CFTypeRef? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue()
            }
            guard (property("idVendor") as? NSNumber)?.intValue == 1452,
                  let product = property("USB Product Name") as? String,
                  product.hasPrefix("iPhone") || product.hasPrefix("iPad"),
                  let serial = property("USB Serial Number") as? String else { continue }

            // USB reports modern device identifiers without the separator used by CoreDevice.
            let hex = serial.filter { $0 != "-" }.uppercased()
            guard (hex.count == 24 || hex.count == 40),
                  hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else { continue }
            let udid = hex.count == 24 ? String(hex.prefix(8)) + "-" + String(hex.dropFirst(8)) : hex
            guard !devices.contains(where: { $0.id == udid }) else { continue }
            devices.append(ConnectedDevice(identifier: udid, hardwareProperties: Hardware(productType: product),
                                           deviceProperties: nil, connectionProperties: nil))
        }
        return devices.sorted { $0.id < $1.id }
    }

    var id: String { identifier }
    var displayName: String { deviceProperties?.name ?? String(id.suffix(4)) }
    var kind: String {
        hardwareProperties?.productType?.hasPrefix("iPhone") == true ? "iPhone" : "iPad"
    }
    var linkType: String {
        guard let transport = connectionProperties?.transportType?.lowercased() else {
            return connectionProperties == nil ? "USB" : "已连接"
        }
        if transport.contains("wireless") || transport.contains("wifi") || transport.contains("network") {
            return "Wi-Fi"
        }
        if transport.contains("wired") || transport.contains("usb") {
            return "USB"
        }
        return "已连接"
    }

    static func available(from data: Data) throws -> [ConnectedDevice] {
        try JSONDecoder().decode(Response.self, from: data).result.devices.filter { device in
            let product = device.hardwareProperties?.productType ?? ""
            return (product.hasPrefix("iPhone") || product.hasPrefix("iPad"))
                && device.connectionProperties?.pairingState == "paired"
                && device.connectionProperties?.tunnelState == "connected"
        }
    }

    static func discover() throws -> [ConnectedDevice] {
        let usb = usbDevices()
        if !usb.isEmpty { return usb }

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["devicectl", "list", "devices", "--timeout", "5", "--json-output", "-"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        return try available(from: data)
    }
}

// Invert the GCJ-02 offset without changing the coordinate shown on the map.
func wgs84(from point: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
    var estimate = point
    let pi = Double.pi
    let axis = 6_378_245.0
    let eccentricitySquared = 0.006693421622965943
    for _ in 0..<6 {
        let x = estimate.longitude - 105
        let y = estimate.latitude - 35
        let common = (20 * sin(6 * x * pi) + 20 * sin(2 * x * pi)) * 2 / 3
        let latitudeWave = (20 * sin(y * pi) + 40 * sin(y * pi / 3)
            + 160 * sin(y * pi / 12) + 320 * sin(y * pi / 30)) * 2 / 3
        let longitudeWave = (20 * sin(x * pi) + 40 * sin(x * pi / 3)
            + 150 * sin(x * pi / 12) + 300 * sin(x * pi / 30)) * 2 / 3
        let latitudeOffset = -100 + 2*x + 3*y + 0.2*y*y + 0.1*x*y
            + 0.2*sqrt(abs(x)) + common + latitudeWave
        let longitudeOffset = 300 + x + 2*y + 0.1*x*x + 0.1*x*y
            + 0.1*sqrt(abs(x)) + common + longitudeWave
        let radians = estimate.latitude * pi / 180
        let factor = 1 - eccentricitySquared * pow(sin(radians), 2)
        let latitudeScale = axis * (1 - eccentricitySquared) / pow(factor, 1.5)
        let longitudeScale = axis * cos(radians) / sqrt(factor)
        estimate.latitude = point.latitude - latitudeOffset * 180 / (latitudeScale * pi)
        estimate.longitude = point.longitude - longitudeOffset * 180 / (longitudeScale * pi)
    }
    return estimate
}
