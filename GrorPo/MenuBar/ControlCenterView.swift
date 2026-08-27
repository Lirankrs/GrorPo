import AppKit
import SwiftUI

private enum ControlCenterSection: String, CaseIterable, Identifiable {
    case overview = "Mac"
    case awake = "Secure"
    case speed = "Speed"
    case pockets = "Pockets"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .awake: "lock.shield.fill"
        case .speed: "network"
        case .pockets: "shippingbox.fill"
        }
    }
}

struct ControlCenterView: View {
    @ObservedObject var manager: ShelfManager
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var metrics: SystemMetricsMonitor
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var secureWork: SecureWorkModeController
    @ObservedObject var speedTest: InternetSpeedTestService
    let openSettings: () -> Void
    let showAbout: () -> Void
    let quit: () -> Void

    @State private var selection: ControlCenterSection = .overview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            tabBar
                .padding(.horizontal, 14)
                .padding(.top, 13)
                .padding(.bottom, 12)
            Divider()
            Group {
                switch selection {
                case .overview: overview
                case .awake: awake
                case .speed: speed
                case .pockets: pockets
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(16)
            .id(selection)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            Divider()
            footer.padding(12)
        }
        .frame(width: 420, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(ControlCenterSection.allCases) { section in
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { selection = section }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: section.symbol).font(.system(size: 15, weight: .semibold))
                        Text(section.rawValue).font(.caption2.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(selection == section ? Color.accentColor : Color.secondary)
                    .background(
                        selection == section ? Color.accentColor.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.rawValue)
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Mac at a glance", detail: "Live while this panel is open")
            VStack(spacing: 0) {
                MetricRow(title: "CPU", symbol: "cpu", value: metrics.cpuUsage, detail: "Total processor load", tint: .blue)
                Divider().padding(.leading, 42)
                MetricRow(
                    title: "GPU",
                    symbol: "rectangle.3.group",
                    value: metrics.gpuUsage,
                    detail: metrics.gpuUsage == nil ? "Not exposed by this Mac" : "Graphics processor load",
                    tint: .purple
                )
                Divider().padding(.leading, 42)
                BatteryMetricRow(snapshot: metrics.battery)
            }
            .panelSurface()

            Button { manager.createShelf(reason: .menuBar) } label: {
                Label("New Drop Pocket", systemImage: "plus.square.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(" ", modifiers: [.option, .shift])

            Text("Drag files onto the menu-bar icon, or open a Pocket and drop them there.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var awake: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("Secure Work Mode", detail: secureWork.statusText)
                VStack(alignment: .leading, spacing: 0) {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Let agents work. Lock the screen.").font(.headline)
                            Text("Keeps the Mac awake while macOS protects the session with your normal login password or Touch ID.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: secureWork.isActive ? "lock.shield.fill" : "lock.shield")
                            .font(.title2)
                            .foregroundStyle(secureWork.isActive ? Color.green : Color.accentColor)
                    }
                    .padding(14)
                    Divider().padding(.leading, 14)
                    Toggle("Stop Keep Awake when I unlock", isOn: Binding(
                        get: { secureWork.stopsOnUnlock },
                        set: { secureWork.stopsOnUnlock = $0 }
                    ))
                    .padding(14)
                }
                .panelSurface()

                if secureWork.isActive {
                    Button(role: .cancel) { secureWork.stop() } label: {
                        Label("Stop Secure Work", systemImage: "lock.open").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else if secureWork.lockPermissionGranted {
                    Button { secureWork.activateAndLock() } label: {
                        Label("Lock & Keep Working", systemImage: "lock.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(secureWork.isLocking)
                } else {
                    Button { secureWork.requestLockPermission() } label: {
                        Label("Allow One-Click Lock", systemImage: "hand.raised.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                if let error = secureWork.lastError {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Open System Settings") { secureWork.openAccessibilitySettings() }
                            Button("Check Again") { secureWork.refreshPermissionStatus() }
                        }
                        .controlSize(.small)
                    }
                }

                Divider().padding(.vertical, 2)
                sectionHeader("Keep Awake", detail: keepAwake.statusText)
                VStack(spacing: 0) {
                    Toggle(isOn: Binding(
                        get: { keepAwake.isActive },
                        set: { keepAwake.setActive($0) }
                    )) {
                        Label("Keep this Mac awake", systemImage: "moon.zzz").font(.headline)
                    }
                    .toggleStyle(.switch)
                    .padding(14)
                    Divider().padding(.leading, 14)
                    HStack {
                        Text("Duration")
                        Spacer()
                        Picker("Duration", selection: $keepAwake.duration) {
                            ForEach(KeepAwakeDuration.allCases) { duration in Text(duration.title).tag(duration) }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                    }
                    .padding(14)
                    if keepAwake.duration == .custom {
                        Divider().padding(.leading, 14)
                        HStack {
                            Text("Minutes")
                            Spacer()
                            TextField("Minutes", value: customMinutesBinding, format: .number)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 70)
                                .textFieldStyle(.roundedBorder)
                            Stepper("Minutes", value: customMinutesBinding, in: 1...10_080)
                                .labelsHidden()
                        }
                        .padding(14)
                        .help("Enter any duration from 1 minute up to 7 days")
                    }
                    Divider().padding(.leading, 14)
                    Toggle("Keep display awake too", isOn: $keepAwake.keepDisplayAwake)
                        .disabled(secureWork.isActive)
                        .help(secureWork.isActive ? "Secure Work lets the display sleep while the Mac stays awake." : "Prevent display sleep as well as idle system sleep.")
                        .padding(14)
                }
                .panelSurface()
                .onChange(of: keepAwake.duration) { _, _ in keepAwake.applyConfigurationChange() }
                .onChange(of: keepAwake.customMinutes) { _, _ in keepAwake.applyConfigurationChange() }
                .onChange(of: keepAwake.keepDisplayAwake) { _, _ in keepAwake.applyConfigurationChange() }

                if let error = keepAwake.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                Label("Keep the lid open. Lid-close, thermal, low-battery, and manual sleep still follow macOS safety rules.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, 3)
        }
        .onAppear { secureWork.refreshPermissionStatus() }
    }

    private var customMinutesBinding: Binding<Int> {
        Binding(
            get: { keepAwake.customMinutes },
            set: { keepAwake.customMinutes = min(max($0, 1), 10_080) }
        )
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Internet Speed", detail: speedTest.phase.title)
            VStack(spacing: 0) {
                SpeedResultRow(title: "Latency", symbol: "timer", value: formattedLatency)
                Divider().padding(.leading, 42)
                SpeedResultRow(title: "Download", symbol: "arrow.down", value: formattedSpeed(speedTest.downloadMbps))
                Divider().padding(.leading, 42)
                SpeedResultRow(title: "Upload", symbol: "arrow.up", value: formattedSpeed(speedTest.uploadMbps))
            }
            .panelSurface()

            if speedTest.phase.isRunning {
                ProgressView(value: speedTest.phase.progress).progressViewStyle(.linear)
                Button("Cancel Test", role: .cancel) { speedTest.cancel() }.frame(maxWidth: .infinity)
            } else {
                Button { speedTest.start() } label: {
                    Label(speedTest.phase == .complete ? "Test Again" : "Run Speed Test", systemImage: "speedometer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            if let error = speedTest.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Runs only when you click the button. Uses about 12 MB and connects to Cloudflare’s speed service.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pockets: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeader("Pockets", detail: "\(manager.shelves.count) open")
                Spacer()
                Button("Library", systemImage: "rectangle.stack") { manager.showOrbitLibrary() }
            }
            Toggle(isOn: Binding(
                get: { preferences.value.screenshotTextNoteEnabled },
                set: { preferences.value.screenshotTextNoteEnabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Screenshot Text Pop-up", systemImage: "text.viewfinder")
                        .font(.headline)
                    Text("Show an editable OCR note after screenshots with text")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .padding(11)
            .panelSurface()
            if recentPockets.isEmpty {
                ContentUnavailableView(
                    "No Pockets Yet",
                    systemImage: "shippingbox",
                    description: Text("Create one, then drop files into it.")
                )
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(recentPockets.prefix(5)) { pocket in
                            Button {
                                if manager.shelf(withID: pocket.id) == nil { manager.restore(pocket) }
                                manager.showAllShelves()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: pocket.isPinned ? "pin.fill" : "shippingbox")
                                        .frame(width: 24)
                                        .foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(manager.preferences.value.privacyModeEnabled || pocket.isPrivate ? "Private Pocket" : pocket.displayTitle)
                                            .lineLimit(1)
                                        Text("\(pocket.items.count) item\(pocket.items.count == 1 ? "" : "s")")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 135)
                .panelSurface()
            }
            HStack {
                Button("New Pocket", systemImage: "plus") { manager.createShelf(reason: .menuBar) }
                Spacer()
                Button("Close All", systemImage: "xmark") { manager.closeAllShelves() }
                    .disabled(manager.shelves.isEmpty)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Settings", systemImage: "gearshape") { openSettings() }.frame(maxWidth: .infinity)
            Button("About", systemImage: "info.circle") { showAbout() }.frame(maxWidth: .infinity)
            Button("Quit", systemImage: "power") { quit() }.frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    private var recentPockets: [Shelf] {
        var seen = Set<UUID>()
        return (manager.shelves + manager.pinnedShelves + manager.recentShelves)
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var formattedLatency: String {
        guard let value = speedTest.latencyMilliseconds else { return "—" }
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + " ms"
    }

    private func formattedSpeed(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + " Mbps"
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title3.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct MetricRow: View {
    let title: String
    let symbol: String
    let value: Double?
    let detail: String
    let tint: Color

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).frame(width: 25).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text(value.map { $0.formatted(.number.precision(.fractionLength(0))) + "%" } ?? "—")
                        .font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
                }
                ProgressView(value: value ?? 0, total: 100).tint(tint)
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}

private struct BatteryMetricRow: View {
    let snapshot: BatterySnapshot?

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: batterySymbol).frame(width: 25).font(.system(size: 16, weight: .semibold)).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Battery").font(.headline)
                    Spacer()
                    Text(snapshot.map { $0.percentage.formatted(.number.precision(.fractionLength(0))) + "%" } ?? "—")
                        .font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
                }
                ProgressView(value: snapshot?.percentage ?? 0, total: 100).tint(.green)
                Text(snapshot?.statusText ?? "No battery detected").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .accessibilityElement(children: .combine)
    }

    private var batterySymbol: String {
        guard let snapshot else { return "battery.0percent" }
        if snapshot.isCharging { return "battery.100percent.bolt" }
        switch snapshot.percentage {
        case 75...: return "battery.100percent"
        case 40...: return "battery.50percent"
        case 10...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

private struct SpeedResultRow: View {
    let title: String
    let symbol: String
    let value: String

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).frame(width: 25).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Spacer()
            Text(value).font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
        }
        .padding(13)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func panelSurface() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}
