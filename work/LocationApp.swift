import SwiftUI
import MapKit
import IOKit

@main
struct LocationApp: App {
    var body: some Scene {
        WindowGroup("Earth Hopper") {
            LocationView()
                .frame(minWidth: 820, minHeight: 580)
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
    @State() private var showLogDetails = false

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

    private var selectedDevice: ConnectedDevice? {
        devices.first(where: { $0.id == deviceID })
    }

    private var statusHeadline: String {
        status.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
    }

    var body: some View {
        ZStack {
            // Content Layer: Full-bleed interactive Apple Map
            MapReader { proxy in
                Map(position: $position) {
                    if let coordinate {
                        Marker("选定位置", coordinate: coordinate)
                            .tint(.blue)
                    }
                }
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .gesture(SpatialTapGesture().onEnded { tap in
                    guard let point = proxy.convert(tap.location, from: .local) else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        latitude = String(format: "%.8f", point.latitude)
                        longitude = String(format: "%.8f", point.longitude)
                    }
                })
            }

            // Functional Layer: Floating Liquid Glass HUD & Control Dock
            VStack(spacing: 0) {
                topHUD
                    .padding(.top, 12)
                    .padding(.horizontal, 16)

                Spacer()

                bottomDock
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
            }
        }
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

    // MARK: - Top Floating Glass HUD (40pt uniform row height)

    private var topHUD: some View {
        LiquidGlassGroup(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                // Device Selector / Status Pill (40pt height)
                HStack(spacing: 8) {
                    Circle()
                        .fill(deviceIndicatorColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: deviceIndicatorColor.opacity(0.6), radius: 4)

                    if devices.isEmpty {
                        Text(deviceStatus)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Menu {
                            ForEach(devices) { device in
                                Button {
                                    deviceID = device.id
                                } label: {
                                    Label(
                                        "\(device.kind) · \(device.linkType) · \(device.displayName)",
                                        systemImage: device.linkType == "Wi-Fi" ? "wifi" : "cable.connector"
                                    )
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: selectedDevice?.linkType == "Wi-Fi" ? "wifi" : "iphone")
                                    .font(.system(size: 13, weight: .semibold))
                                if let device = selectedDevice {
                                    Text(device.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(device.linkType)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("请选择设备")
                                        .font(.system(size: 13, weight: .medium))
                                }
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(running)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .liquidGlassCapsule(interactive: true)

                Spacer(minLength: 16)

                // GCJ-02 Coordinate Conversion Pill (40pt height)
                HStack(spacing: 8) {
                    Text("GCJ‑02 → WGS‑84")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                    Toggle("", isOn: $convertGCJ)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .liquidGlassCapsule(interactive: true)
                .help("发送时将中国大陆地图常用的 GCJ-02 坐标转换为 WGS-84")
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.82), value: devices.count)
        }
    }

    private var deviceIndicatorColor: Color {
        if running || !progress.isEmpty { return .orange }
        if selectedDevice != nil { return .green }
        return .secondary
    }

    // MARK: - Bottom Floating Liquid Glass Dock (48pt uniform row height, no glass-on-glass)

    private var bottomDock: some View {
        VStack(alignment: .center, spacing: 12) {
            // Arrive (Toast): Floating Status / Log Pill (12pt above main dock)
            if !status.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: status.contains("失败") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(status.contains("失败") ? .orange : .green)
                            .font(.system(size: 13))
                        Text(statusHeadline)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                showLogDetails.toggle()
                            }
                        } label: {
                            Image(systemName: showLogDetails ? "chevron.down" : "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(showLogDetails ? "收起详情" : "展开详情")

                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                status = ""
                                showLogDetails = false
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("关闭提示")
                    }

                    if showLogDetails {
                        Divider().opacity(0.3)
                        ScrollView {
                            Text(status)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 110)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 680)
                .liquidGlassSurface(cornerRadius: showLogDetails ? 18 : 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Main Control Row: 48pt uniform height, 16pt between groups, 8pt between glass buttons
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 16) {
                    // Group 1: Coordinate Input Bar (one shared glass body, 48pt height)
                    HStack(spacing: 8) {
                        coordinateField(title: "纬度", text: $latitude)
                        Divider()
                            .frame(height: 18)
                            .opacity(0.3)
                        coordinateField(title: "经度", text: $longitude)
                        Divider()
                            .frame(height: 18)
                            .opacity(0.3)
                        Button {
                            guard let coordinate else { return }
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                position = .region(MKCoordinateRegion(
                                    center: coordinate, latitudinalMeters: 1400, longitudinalMeters: 1400
                                ))
                            }
                        } label: {
                            Image(systemName: "scope")
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 32, height: 32)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(coordinate == nil)
                        .help("将地图视野移动到当前坐标")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .frame(height: 48)
                    .liquidGlassCapsule(interactive: true)

                    // Group 2: Actions (8pt gap between separate glass buttons, 48pt height)
                    HStack(spacing: 8) {
                        Button {
                            send(["clear"], success: "Xcode 已清除模拟定位。")
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("恢复定位")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCapsule(interactive: true)
                        .disabled(running || deviceID == nil)
                        .opacity((running || deviceID == nil) ? 0.5 : 1)

                        Button {
                            guard let coordinate else { return }
                            let target = convertGCJ ? wgs84(from: coordinate) : coordinate
                            send(["coordinate", "--latitude=\(target.latitude)", "--longitude=\(target.longitude)"],
                                 success: "Xcode 命令执行成功。请在设备上核对当前位置。",
                                 request: String(format: "发送给 Xcode 的坐标（纬度，经度）：%.8f, %.8f",
                                                 target.latitude, target.longitude))
                        } label: {
                            HStack(spacing: 8) {
                                if running || !progress.isEmpty {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "location.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                Text(running ? "正在发送…" : (!progress.isEmpty ? "准备连接…" : "应用模拟位置"))
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 48)
                            .background(Color.blue.opacity(0.85), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCapsule(interactive: true)
                        .disabled(running || coordinate == nil || deviceID == nil)
                        .opacity((running || coordinate == nil || deviceID == nil) ? 0.5 : 1)
                    }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showLogDetails)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: status)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: running)
    }

    private func coordinateField(title: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(width: 106)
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

// MARK: - Liquid Glass Helpers (macOS 26+ Native with macOS 14+ Fallback)

private struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

private extension View {
    @ViewBuilder
    func liquidGlassSurface(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.45), .white.opacity(0.12), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        }
    }

    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool) -> some View {
        if #available(macOS 26, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                self.glassEffect(.regular, in: .capsule)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.45), .white.opacity(0.12), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func liquidGlassButton(prominent: Bool) -> some View {
        if #available(macOS 26, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}
