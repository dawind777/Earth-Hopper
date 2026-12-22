import SwiftUI
import MapKit
import IOKit
import AppKit

@main
struct LocationApp: App {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("earthHopper.language") private var languageCode = AppLanguage.zhHans.rawValue

    private var l10n: L10n { L10n(code: languageCode) }

    var body: some Scene {
        WindowGroup("Earth Hopper") {
            LocationView()
                .frame(minWidth: 820, minHeight: 580)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(l10n.aboutMenuTitle) {
                    openWindow(id: "about")
                }
                Divider()
                Menu(l10n.languageMenuTitle) {
                    Picker(l10n.languageMenuTitle, selection: $languageCode) {
                        Text("简体中文").tag(AppLanguage.zhHans.rawValue)
                        Text("English").tag(AppLanguage.en.rawValue)
                    }
                    .pickerStyle(.inline)
                }
            }
        }

        Window(l10n.aboutWindowTitle, id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
    }
}

struct LocationView: View {
    @AppStorage("earthHopper.language") private var languageCode = AppLanguage.zhHans.rawValue
    @State() private var devices: [ConnectedDevice] = []
    @State() private var deviceID: String?
    @State() private var deviceDiscoveryFailed = false
    @State() private var hasDiscoveredOnce = false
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
    @State() private var history: [LocationHistoryItem] = LocationHistoryStore.load()
    @State() private var showHistory = false
    @State() private var didRestoreInitialLocation = false
    @State() private var searchQuery = ""
    @State() private var searchResults: [SearchPlace] = []
    @State() private var isSearching = false
    @State() private var showSearchPopover = false

    private struct Preparation {
        let id = UUID()
        let device: String
        let task: Task<CommandResult, Never>
    }

    private var l10n: L10n { L10n(code: languageCode) }

    private var deviceStatusText: String {
        if !hasDiscoveredOnce { return l10n.detectingDevices }
        return deviceDiscoveryFailed ? l10n.deviceDiscoveryFailed : l10n.noDevicesFound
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
                        Marker(l10n.selectedLocation, coordinate: coordinate)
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
        .onAppear {
            guard !didRestoreInitialLocation else { return }
            didRestoreInitialLocation = true
            if let latest = history.first {
                selectHistoryItem(latest, animated: false)
            }
        }
        .onChange(of: deviceID) { _, target in
            preparation = nil
            if !running { prepareInBackground(target) }
        }
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                searchResults = []
                isSearching = false
                showSearchPopover = false
                return
            }
            isSearching = true
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
            await performSearch(query: trimmed)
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
                        Text(deviceStatusText)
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
                                        "\(device.kind) · \(device.linkType(isEnglish: l10n.isEnglish)) · \(device.displayName)",
                                        systemImage: device.isWireless ? "wifi" : "cable.connector"
                                    )
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: selectedDevice?.isWireless == true ? "wifi" : "iphone")
                                    .font(.system(size: 13, weight: .semibold))
                                if let device = selectedDevice {
                                    Text(device.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(device.linkType(isEnglish: l10n.isEnglish))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(l10n.selectDevice)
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

                Spacer(minLength: 8)

                // Location Search Field (40pt height, centered in top bar)
                HStack(spacing: 8) {
                    if isSearching {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    TextField(l10n.searchPlaceholder, text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit {
                            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            Task { await performSearch(query: trimmed) }
                        }
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            searchResults = []
                            showSearchPopover = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(minWidth: 180, maxWidth: 260, minHeight: 40, maxHeight: 40)
                .liquidGlassCapsule(interactive: true)
                .popover(isPresented: $showSearchPopover, arrowEdge: .bottom) {
                    searchPopover
                }

                Spacer(minLength: 8)

                // History Popover Pill (40pt height)
                Button {
                    showHistory.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                        Text(l10n.historyButton)
                            .font(.system(size: 12, weight: .medium))
                        if !history.isEmpty {
                            Text("\(history.count)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .liquidGlassCapsule(interactive: true)
                .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                    historyPopover
                }
                .help(l10n.historyHelp)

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
                .help(l10n.gcjHelp)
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
                        coordinateField(title: l10n.latitudeLabel, text: $latitude)
                        Divider()
                            .frame(height: 18)
                            .opacity(0.3)
                        coordinateField(title: l10n.longitudeLabel, text: $longitude)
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
                        .help(l10n.focusHelp)
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .frame(height: 48)
                    .liquidGlassCapsule(interactive: true)

                    // Group 2: Actions (8pt gap between separate glass buttons, 48pt height)
                    HStack(spacing: 8) {
                        Button {
                            send(["clear"], success: l10n.clearSuccess)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(l10n.restoreButton)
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
                            recordHistory(coordinate)
                            let target = convertGCJ ? wgs84(from: coordinate) : coordinate
                            send(["coordinate", "--latitude=\(target.latitude)", "--longitude=\(target.longitude)"],
                                 success: l10n.applySuccess,
                                 request: String(format: l10n.sentCoordFormat,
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
                                Text(running ? l10n.sending : (!progress.isEmpty ? l10n.preparing : l10n.applyButton))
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

    // MARK: - Search Popover & Actions

    private var searchPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            if searchResults.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20))
                        .foregroundStyle(.tertiary)
                    Text(isSearching ? l10n.searching : l10n.noSearchResults)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(searchResults) { place in
                            Button {
                                selectSearchPlace(place)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(place.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !place.subtitle.isEmpty {
                                        Text(place.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 280)
    }

    private func performSearch(query: String) async {
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let current = coordinate {
            request.region = MKCoordinateRegion(
                center: current,
                latitudinalMeters: 50_000,
                longitudinalMeters: 50_000
            )
        }
        let search = MKLocalSearch(request: request)
        do {
            let response = try await search.start()
            guard !Task.isCancelled else { return }
            let places = response.mapItems.prefix(8).map { item -> SearchPlace in
                let placemark = item.placemark
                let addressParts = [placemark.administrativeArea, placemark.locality, placemark.subLocality, placemark.thoroughfare]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                let uniqueAddress = addressParts.reduce(into: [String]()) { result, part in
                    if !result.contains(part) { result.append(part) }
                }
                return SearchPlace(
                    name: item.name ?? uniqueAddress.last ?? query,
                    subtitle: uniqueAddress.joined(separator: " "),
                    coordinate: placemark.coordinate
                )
            }
            searchResults = places
            isSearching = false
            showSearchPopover = true
        } catch {
            guard !Task.isCancelled else { return }
            searchResults = []
            isSearching = false
            showSearchPopover = true
        }
    }

    private func selectSearchPlace(_ place: SearchPlace) {
        latitude = String(format: "%.8f", place.coordinate.latitude)
        longitude = String(format: "%.8f", place.coordinate.longitude)
        showSearchPopover = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            position = .region(MKCoordinateRegion(
                center: place.coordinate,
                latitudinalMeters: 1400,
                longitudinalMeters: 1400
            ))
        }
    }

    // MARK: - History Popover & Actions

    private var historyPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(l10n.historyTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !history.isEmpty {
                    Button(l10n.clearAll) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            history.removeAll()
                            LocationHistoryStore.save(history)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if history.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text(l10n.noHistoryTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(l10n.noHistorySubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(history) { item in
                            HStack(spacing: 8) {
                                Button {
                                    selectHistoryItem(item, animated: true)
                                    showHistory = false
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(item.title)
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(item.timestamp, style: .relative)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text(String(format: "%.6f, %.6f", item.latitude, item.longitude))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        history.removeAll { $0.id == item.id }
                                        LocationHistoryStore.save(history)
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.tertiary)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                                .help("删除此条记录")
                            }
                            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 320)
            }
        }
        .frame(width: 300)
    }

    private func selectHistoryItem(_ item: LocationHistoryItem, animated: Bool) {
        latitude = String(format: "%.8f", item.latitude)
        longitude = String(format: "%.8f", item.longitude)
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: item.latitude, longitude: item.longitude),
            latitudinalMeters: 1400,
            longitudinalMeters: 1400
        )
        if animated {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                position = .region(region)
            }
        } else {
            position = .region(region)
        }
    }

    private func recordHistory(_ point: CLLocationCoordinate2D) {
        let fallbackTitle = String(format: "%.4f, %.4f", point.latitude, point.longitude)
        var existingTitle: String?
        if let index = history.firstIndex(where: {
            abs($0.latitude - point.latitude) < 0.0001 && abs($0.longitude - point.longitude) < 0.0001
        }) {
            existingTitle = history[index].title
            history.remove(at: index)
        }

        let itemID = UUID()
        let initialTitle = existingTitle ?? fallbackTitle
        let newItem = LocationHistoryItem(
            id: itemID,
            latitude: point.latitude,
            longitude: point.longitude,
            title: initialTitle,
            timestamp: Date()
        )
        history.insert(newItem, at: 0)
        if history.count > LocationHistoryStore.maxItems {
            history = Array(history.prefix(LocationHistoryStore.maxItems))
        }
        LocationHistoryStore.save(history)

        // Reverse geocode in background if we don't already have a human-readable place name
        if existingTitle == nil || existingTitle == fallbackTitle {
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            Task {
                guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return }
                let parts = [placemark.locality, placemark.subLocality, placemark.name]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                let uniqueParts = parts.reduce(into: [String]()) { result, part in
                    if !result.contains(part) { result.append(part) }
                }
                guard !uniqueParts.isEmpty else { return }
                let resolvedTitle = uniqueParts.prefix(2).joined(separator: " · ")
                await MainActor.run {
                    if let idx = history.firstIndex(where: { $0.id == itemID }) {
                        history[idx].title = resolvedTitle
                        LocationHistoryStore.save(history)
                    }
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
        hasDiscoveredOnce = true
        deviceDiscoveryFailed = (discovered == nil)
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
    var isWireless: Bool {
        guard let transport = connectionProperties?.transportType?.lowercased() else { return false }
        return transport.contains("wireless") || transport.contains("wifi") || transport.contains("network")
    }
    func linkType(isEnglish: Bool) -> String {
        guard let transport = connectionProperties?.transportType?.lowercased() else {
            return connectionProperties == nil ? "USB" : (isEnglish ? "Connected" : "已连接")
        }
        if transport.contains("wireless") || transport.contains("wifi") || transport.contains("network") {
            return "Wi-Fi"
        }
        if transport.contains("wired") || transport.contains("usb") {
            return "USB"
        }
        return isEnglish ? "Connected" : "已连接"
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

// MARK: - Localization (Simplified Chinese & English)

private enum AppLanguage: String {
    case zhHans = "zh-Hans"
    case en = "en"
}

private struct L10n {
    let isEnglish: Bool

    init(code: String) {
        self.isEnglish = (code == AppLanguage.en.rawValue)
    }

    var aboutMenuTitle: String { isEnglish ? "About Earth Hopper" : "关于 Earth Hopper" }
    var aboutWindowTitle: String { isEnglish ? "About Earth Hopper" : "关于 Earth Hopper" }
    var languageMenuTitle: String { isEnglish ? "Language" : "语言" }
    var detectingDevices: String { isEnglish ? "Detecting devices…" : "正在检测设备…" }
    var deviceDiscoveryFailed: String { isEnglish ? "Xcode device discovery failed, retrying…" : "Xcode 设备检测失败，正在重试…" }
    var noDevicesFound: String { isEnglish ? "No paired device found. Connect via USB or Wi-Fi." : "未发现可用设备。请先通过 USB 配对，再连接同一 Wi-Fi 网络。" }
    var selectedLocation: String { isEnglish ? "Selected Location" : "选定位置" }
    var selectDevice: String { isEnglish ? "Select Device" : "请选择设备" }
    var searchPlaceholder: String { isEnglish ? "Search place or address…" : "搜索地点或地址…" }
    var searching: String { isEnglish ? "Searching…" : "正在搜索…" }
    var noSearchResults: String { isEnglish ? "No matching places found" : "未找到相关地点" }
    var historyButton: String { isEnglish ? "History" : "历史记录" }
    var historyTitle: String { isEnglish ? "Location History" : "定位历史" }
    var historyHelp: String { isEnglish ? "View and jump to recent simulated locations" : "查看并快速切换历史定位" }
    var clearAll: String { isEnglish ? "Clear" : "清空" }
    var noHistoryTitle: String { isEnglish ? "No Location History" : "暂无定位历史" }
    var noHistorySubtitle: String { isEnglish ? "Applied locations will be saved here automatically" : "应用模拟位置后会自动保存在这里" }
    var gcjHelp: String { isEnglish ? "Convert GCJ-02 (China map) coordinates to WGS-84 when sending" : "发送时将中国大陆地图常用的 GCJ-02 坐标转换为 WGS-84" }
    var latitudeLabel: String { isEnglish ? "Lat" : "纬度" }
    var longitudeLabel: String { isEnglish ? "Lon" : "经度" }
    var focusHelp: String { isEnglish ? "Center map on entered coordinates" : "将地图视野移动到当前坐标" }
    var restoreButton: String { isEnglish ? "Restore" : "恢复定位" }
    var applyButton: String { isEnglish ? "Apply Location" : "应用模拟位置" }
    var sending: String { isEnglish ? "Sending…" : "正在发送…" }
    var preparing: String { isEnglish ? "Preparing…" : "准备连接…" }
    var clearSuccess: String { isEnglish ? "Simulated location cleared by Xcode." : "Xcode 已清除模拟定位。" }
    var applySuccess: String { isEnglish ? "Location applied. Check your device." : "Xcode 命令执行成功。请在设备上核对当前位置。" }
    var sentCoordFormat: String { isEnglish ? "Sent to Xcode (lat, lon): %.8f, %.8f" : "发送给 Xcode 的坐标（纬度，经度）：%.8f, %.8f" }
    var checkUpdates: String { isEnglish ? "Check for Updates" : "检查更新" }
    var checkingUpdates: String { isEnglish ? "Checking…" : "正在检查更新…" }
    var upToDateFormat: String { isEnglish ? "You're up to date (%@)" : "当前已是最新版本 (%@)" }
    var newVersionFormat: String { isEnglish ? "New version %@ available" : "发现新版本 %@" }
    var downloadLink: String { isEnglish ? "Download" : "前往下载" }
    var updateCheckFailed: String { isEnglish ? "Update check failed. Try again later." : "检查更新失败，请稍后重试" }
    var networkFailed: String { isEnglish ? "Network error. Check your connection." : "网络请求失败，请检查网络连接" }
}

// MARK: - About Window & Update Checker

private struct AboutView: View {
    @AppStorage("earthHopper.language") private var languageCode = AppLanguage.zhHans.rawValue
    @State private var updateState: UpdateState = .idle

    private var l10n: L10n { L10n(code: languageCode) }

    private enum UpdateState {
        case idle
        case checking
        case upToDate(String)
        case available(version: String, url: URL)
        case failed(String)
    }

    private var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2"
    }

    private var buildVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "3"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 76, height: 76)

            VStack(spacing: 4) {
                Text("Earth Hopper")
                    .font(.system(size: 20, weight: .bold))
                Text("Version \(shortVersion) (\(buildVersion))")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            if let websiteURL = URL(string: "https://crescentarc.cc/") {
                Link(destination: websiteURL) {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 12))
                        Text("https://crescentarc.cc/")
                            .font(.system(size: 12, weight: .medium))
                    }
                }
            }

            Divider()
                .padding(.vertical, 2)

            VStack(spacing: 10) {
                Button {
                    Task { await checkForUpdates() }
                } label: {
                    HStack(spacing: 8) {
                        if case .checking = updateState {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text(isChecking ? l10n.checkingUpdates : l10n.checkUpdates)
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 22)
                    .frame(minWidth: 164, minHeight: 40, maxHeight: 40)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .liquidGlassCapsule(interactive: true)
                .disabled(isChecking)
                .opacity(isChecking ? 0.7 : 1)

                switch updateState {
                case .idle, .checking:
                    EmptyView()
                case .upToDate(let current):
                    Text(String(format: l10n.upToDateFormat, current))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                case .available(let version, let url):
                    HStack(spacing: 6) {
                        Text(String(format: l10n.newVersionFormat, version))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.green)
                        Link(l10n.downloadLink, destination: url)
                            .font(.system(size: 11, weight: .semibold))
                    }
                case .failed(let message):
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: 310)
    }

    private var isChecking: Bool {
        if case .checking = updateState { return true }
        return false
    }

    private func checkForUpdates() async {
        updateState = .checking
        guard let url = URL(string: "https://api.github.com/repos/dawind777/Earth-Hopper/releases/latest") else {
            updateState = .failed(l10n.updateCheckFailed)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Earth-Hopper/\(shortVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                updateState = .upToDate(shortVersion)
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                updateState = .failed(l10n.updateCheckFailed)
                return
            }
            struct Release: Decodable {
                let tag_name: String
                let html_url: String
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let latest = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if latest.compare(shortVersion, options: .numeric) == .orderedDescending,
               let releaseURL = URL(string: release.html_url) {
                updateState = .available(version: release.tag_name, url: releaseURL)
            } else {
                updateState = .upToDate(shortVersion)
            }
        } catch {
            updateState = .failed(l10n.networkFailed)
        }
    }
}

// MARK: - Search & Location History Persistence

private struct SearchPlace: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
}

private struct LocationHistoryItem: Codable, Identifiable, Equatable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    var title: String
    let timestamp: Date
}

private enum LocationHistoryStore {
    static let maxItems = 20
    private static let key = "earthHopper.locationHistory"

    static func load() -> [LocationHistoryItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([LocationHistoryItem].self, from: data) else {
            return []
        }
        return items
    }

    static func save(_ items: [LocationHistoryItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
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
