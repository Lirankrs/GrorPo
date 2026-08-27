import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case activation = "Pocket Activation"
    case interaction = "Pocket Interaction"
    case appearance = "Appearance"
    case instantActions = "Drop Pocket"
    case customActions = "Recipes & Actions"
    case folderMonitoring = "Smart Collections"
    case shortcuts = "Keyboard Shortcuts"
    case advanced = "Advanced"
    case about = "About"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: "gear"
        case .activation: "cursorarrow.motionlines"
        case .interaction: "hand.draw"
        case .appearance: "paintbrush"
        case .instantActions: "bolt"
        case .customActions: "wand.and.stars"
        case .folderMonitoring: "folder.badge.gearshape"
        case .shortcuts: "keyboard"
        case .advanced: "terminal"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var manager: ShelfManager
    @State private var selection: SettingsSection? = .general
    @State private var loginError: String?
    @State private var pendingScriptURL: URL?
    @State private var showScriptWarning = false

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 205)
        } detail: {
            Form {
                switch selection ?? .general {
                case .general: general
                case .activation: activation
                case .interaction: interaction
                case .appearance: appearance
                case .instantActions: instantActions
                case .customActions: customActions
                case .folderMonitoring: folderMonitoring
                case .shortcuts: shortcuts
                case .advanced: advanced
                case .about: about
                }
            }
            .formStyle(.grouped)
            .navigationTitle(selection?.rawValue ?? "Settings")
        }
        .frame(minWidth: 720, minHeight: 500)
        .confirmationDialog(
            "Allow This Script?",
            isPresented: $showScriptWarning,
            titleVisibility: .visible
        ) {
            Button("Add Script") { commitPendingScript() }
            Button("Cancel", role: .cancel) { pendingScriptURL = nil }
        } message: {
            Text("Scripts can read or modify every file you pass to them. GrorPo never downloads or runs scripts automatically.")
        }
    }

    private var general: some View {
        Group {
            Section("Startup") {
                Toggle("Launch GrorPo at Login", isOn: launchAtLoginBinding)
                if let loginError { Label(loginError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("Privacy") {
                Label("GrorPo sends no analytics. The speed test connects only when you run it.", systemImage: "hand.raised.fill")
                Toggle("Hide Pocket names and previews", isOn: binding(\.privacyModeEnabled))
                Picker("Auto-clear private references", selection: binding(\.privacyAutoClearMinutes)) {
                    Text("Never").tag(0)
                    Text("15 minutes").tag(15)
                    Text("1 hour").tag(60)
                    Text("24 hours").tag(1_440)
                }
                Toggle("Protect sensitive data in OCR copies and exports", isOn: binding(\.privacyShieldEnabled))
                Toggle("Treat street addresses as sensitive", isOn: binding(\.privacyShieldIncludesAddresses))
                    .disabled(!preferences.value.privacyShieldEnabled)
                    .help("When enabled, street addresses are also hidden in protected text and screenshots.")
                Text("Original files are referenced with bookmarks; they are never copied into a Pocket.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var activation: some View {
        Group {
            Section("Shake Gesture") {
                Toggle("Enable shake activation while dragging", isOn: binding(\.shakeEnabled))
                Picker("Sensitivity", selection: binding(\.shakeSensitivity)) {
                    ForEach(ShakeSensitivity.allCases) { Text($0.title).tag($0) }
                }
                if preferences.value.shakeSensitivity == .custom {
                    Stepper("Direction reversals: \(preferences.value.customShakeReversals)", value: binding(\.customShakeReversals), in: 2...6)
                    Slider(value: binding(\.customShakeDistance), in: 40...260) { Text("Distance") }
                    LabeledContent("Detection window", value: preferences.value.customShakeWindow.formatted(.number.precision(.fractionLength(2))) + " s")
                    Slider(value: binding(\.customShakeWindow), in: 0.25...1.0)
                }
            }
            Section("Placement") {
                Picker("New Pockets", selection: binding(\.defaultShelfLocation)) {
                    ForEach(DefaultShelfLocation.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Drop to MacBook notch", isOn: binding(\.notchDropEnabled))
                    .help("Uses a safe-area heuristic on supported built-in displays.")
            }
            Section("Ignored Applications") {
                if preferences.value.ignoredBundleIdentifiers.isEmpty {
                    Text("Shake activation is enabled in every application.").foregroundStyle(.secondary)
                } else {
                    ForEach(preferences.value.ignoredBundleIdentifiers, id: \.self) { identifier in
                        HStack {
                            Text(identifier).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                preferences.value.ignoredBundleIdentifiers.removeAll { $0 == identifier }
                            }
                            .labelStyle(.iconOnly)
                        }
                    }
                }
                Button("Add Application…", systemImage: "plus") { chooseIgnoredApplication() }
            }
        }
    }

    private var interaction: some View {
        Group {
            Section("Outbound Drag") {
                Toggle("Always copy items when dragging out", isOn: binding(\.alwaysCopyOutbound))
                Toggle("Keep Pocket open after dragging out", isOn: binding(\.keepShelfOpenAfterOutboundDrag))
                Text("Hold Shift during an outbound drag to keep the Pocket open once.")
                    .foregroundStyle(.secondary)
            }
            Section("Pocket Behavior") {
                Toggle("Auto-close empty Pockets", isOn: binding(\.autoCloseEmptyShelf))
                Toggle("Keep Pockets visible across Spaces", isOn: binding(\.shelvesAcrossSpaces))
                Toggle("Snap Pocket positions", isOn: binding(\.snapShelfPositions))
            }
        }
    }

    private var appearance: some View {
        Group {
            Section("Theme") {
                Picker("Appearance", selection: binding(\.appearance)) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                Slider(value: binding(\.materialIntensity), in: 0.35...1) { Text("Material intensity") }
                Slider(value: binding(\.thumbnailSize), in: 52...104) { Text("Thumbnail size") }
            }
            Section("Motion") {
                Toggle("Reduce GrorPo animations", isOn: binding(\.reduceAnimations))
                Text("System Reduce Motion and Reduce Transparency settings are always respected.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var instantActions: some View {
        Group {
            Section("One Simple Drop") {
                Label("Every trigger opens one Pocket. Drop files anywhere inside to keep references to them.", systemImage: "shippingbox")
                Toggle("Show contextual transform actions", isOn: binding(\.showInstantActions))
                Toggle("Learn and rank route destinations", isOn: binding(\.smartRoutingEnabled))
                Toggle("Suggest Recipes from repeated routes", isOn: binding(\.workflowSuggestionsEnabled))
                Text("Transforms and routes remain available after the drop through Pocket commands and Recipes.")
                    .foregroundStyle(.secondary)
            }
            Section("Library") {
                Button("Open Pocket Library…", systemImage: "rectangle.stack") { manager.showOrbitLibrary() }
                LabeledContent("History entries", value: "\(manager.history.count)")
                LabeledContent("Learned destinations", value: "\(manager.destinations.count)")
                LabeledContent("Pending suggestions", value: "\(manager.suggestions.filter { $0.state == .pending }.count)")
            }
        }
    }

    private var customActions: some View {
        Group {
            Section("Reusable Actions") {
                if manager.customActions.isEmpty {
                    Text("No custom actions yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(manager.customActions) { action in
                        HStack {
                            Image(systemName: action.symbolName)
                            VStack(alignment: .leading) {
                                Text(action.name)
                                Text(action.actionType.rawValue).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("Enabled", isOn: Binding(
                                get: { action.enabled },
                                set: { manager.setCustomActionEnabled(action.id, enabled: $0) }
                            )).labelsHidden()
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                manager.removeCustomAction(action.id)
                            }.labelStyle(.iconOnly)
                        }
                    }
                }
            }
            Section("Add") {
                HStack {
                    Button("ZIP Action", systemImage: "archivebox") {
                        manager.addCustomAction(CustomAction(
                            name: "Archive for Sharing",
                            actionType: .zip,
                            parameters: [:],
                            symbolName: "archivebox",
                            enabled: true,
                            appearsInInstantActions: false
                        ))
                    }
                    Button("Script…", systemImage: "terminal") { chooseScript() }
                }
                Text("Script file paths and Pocket item paths are passed as separate arguments—never concatenated into a shell command.")
                    .foregroundStyle(.secondary)
            }
            Section("Batch Recipes") {
                ForEach(manager.recipes) { recipe in
                    Label {
                        VStack(alignment: .leading) {
                            Text(recipe.name)
                            Text(recipe.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: recipe.symbolName)
                    }
                }
                Button("Manage Recipes…", systemImage: "square.stack.3d.up.badge.automatic") { manager.showOrbitLibrary() }
            }
        }
    }

    private var folderMonitoring: some View {
        Group {
            Section("Screenshot Text Note") {
                Toggle("Open an editable Note when a screenshot contains text", isOn: binding(\.screenshotTextNoteEnabled))
                Toggle("Suggest actions for links, dates, addresses, tables, and code", isOn: binding(\.ocrActionsEnabled))
                    .disabled(!preferences.value.screenshotTextNoteEnabled)
                LabeledContent("Screenshot folder") {
                    HStack(spacing: 8) {
                        Text(screenshotFolderDisplayName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { chooseScreenshotFolder() }
                        if preferences.value.screenshotDirectory != nil {
                            Button("Use Desktop") { preferences.value.screenshotDirectory = nil }
                        }
                    }
                }
                Text("Text is recognized privately on this Mac with Apple Vision. Screenshots without readable text stay silent.")
                    .foregroundStyle(.secondary)
            }
            Section("Screenshot Pocket") {
                Toggle("Enable Screenshot Pocket", isOn: binding(\.screenshotShelfEnabled))
                Toggle("Append consecutive screenshots", isOn: binding(\.appendScreenshots))
                    .disabled(!preferences.value.screenshotShelfEnabled)
                Toggle("Copy screenshots to clipboard", isOn: binding(\.copyScreenshotToClipboard))
                    .disabled(!preferences.value.screenshotShelfEnabled)
            }
            Section("Smart Collections") {
                ForEach(manager.smartCollections) { collection in
                    HStack {
                        Label(collection.name, systemImage: collection.source == .screenshots ? "camera.viewfinder" : "folder")
                        Spacer()
                        Toggle("Enabled", isOn: Binding(
                            get: { collection.enabled },
                            set: { manager.setSmartCollectionEnabled(collection.id, enabled: $0) }
                        )).labelsHidden()
                    }
                }
                Button("Add Smart Collection…", systemImage: "plus") { manager.promptToAddSmartCollection() }
            }
            Section("Monitored Folders") {
                if manager.folderMonitorConfigurations.isEmpty {
                    Text("No folders are currently monitored.").foregroundStyle(.secondary)
                } else {
                    ForEach(manager.folderMonitorConfigurations) { configuration in
                        HStack {
                            Label(configuration.name, systemImage: "folder")
                            Spacer()
                            Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                manager.removeFolderMonitor(configuration.id)
                            }.labelStyle(.iconOnly)
                        }
                    }
                }
                Button("Add Folder…", systemImage: "plus") { chooseMonitoredFolder() }
            }
        }
    }

    private var shortcuts: some View {
        Section("Global Shortcuts") {
            LabeledContent("Open Drop Pocket", value: "⌥⇧Space")
            LabeledContent("Pocket from Clipboard", value: "⌥⇧A")
            LabeledContent("Show Pockets", value: "⌥⇧S")
            LabeledContent("Resume Latest Pocket", value: "⌥⇧P")
            LabeledContent("Toggle Privacy Mode", value: "⌥⇧H")
            LabeledContent("Secure Work — Lock & Keep Working", value: "⌥⇧L")
            LabeledContent("Undo GrorPo Action", value: "⌥⌘Z")
            Text("These shortcuts are registered with the macOS hot-key service and do not require Accessibility permission.")
                .foregroundStyle(.secondary)
        }
    }

    private var advanced: some View {
        Group {
            Section("Shell Scripts") {
                Label("Scripts run only when you explicitly add and invoke them. File paths are passed as separate arguments.", systemImage: "lock.shield")
            }
#if DEBUG
            Section("Gesture Debug") {
                LabeledContent("Samples", value: "\(AppEnvironment.shared.shakeMonitor.debugState.sampleCount)")
                LabeledContent("Reversals", value: "\(AppEnvironment.shared.shakeMonitor.debugState.directionReversals)")
                LabeledContent("Peak velocity", value: AppEnvironment.shared.shakeMonitor.debugState.peakVelocity.formatted(.number.precision(.fractionLength(0))))
                LabeledContent("Score", value: AppEnvironment.shared.shakeMonitor.debugState.score.formatted(.number.precision(.fractionLength(2))))
                LabeledContent("Last trigger", value: AppEnvironment.shared.shakeMonitor.debugState.lastTriggeredAt.map { $0.formatted(.number.precision(.fractionLength(2))) + " s" } ?? "None")
                LabeledContent("Pocket frame", value: manager.debugActiveShelfFrame)
                LabeledContent("Active display", value: manager.debugActiveDisplay)
            }
#endif
        }
    }

    private var about: some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 58))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.blue)
                Text("GrorPo").font(.largeTitle.bold())
                Text("Drop it. Keep it handy.").foregroundStyle(.secondary)
                Text("Version 1.0.0")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppPreferences, T>) -> Binding<T> {
        Binding(
            get: { preferences.value[keyPath: keyPath] },
            set: { preferences.value[keyPath: keyPath] = $0 }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { preferences.value.launchAtLogin },
            set: { newValue in
                do {
                    if newValue { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    preferences.value.launchAtLogin = newValue
                    loginError = nil
                } catch { loginError = error.localizedDescription }
            }
        )
    }

    private var screenshotFolderDisplayName: String {
        preferences.value.screenshotDirectory?.path(percentEncoded: false) ?? "Desktop"
    }

    private func chooseScript() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Script or Executable"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingScriptURL = url
        showScriptWarning = true
    }

    private func chooseIgnoredApplication() {
        let panel = NSOpenPanel()
        panel.title = "Ignore Shake Activation in an Application"
        panel.prompt = "Ignore"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK,
              let url = panel.url,
              let identifier = Bundle(url: url)?.bundleIdentifier,
              !preferences.value.ignoredBundleIdentifiers.contains(identifier) else { return }
        preferences.value.ignoredBundleIdentifiers.append(identifier)
    }

    private func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Your Screenshot Folder"
        panel.prompt = "Watch Folder"
        panel.directoryURL = preferences.value.screenshotDirectory
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        preferences.value.screenshotDirectory = url
    }

    private func commitPendingScript() {
        guard let url = pendingScriptURL else { return }
        manager.addCustomAction(CustomAction(
            name: url.deletingPathExtension().lastPathComponent,
            actionType: .script,
            parameters: ["executable": url.path, "argumentsJSON": "[]"],
            symbolName: "terminal",
            enabled: true,
            appearsInInstantActions: false
        ))
        pendingScriptURL = nil
    }

    private func chooseMonitoredFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder to Monitor"
        panel.prompt = "Monitor"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        manager.addFolderMonitor(FolderMonitorConfiguration(
            name: url.lastPathComponent,
            folderURL: url,
            bookmarkData: bookmark
        ))
    }
}
