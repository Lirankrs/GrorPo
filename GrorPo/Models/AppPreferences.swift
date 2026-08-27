import AppKit
import Combine
import Foundation

enum ShakeSensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case low, medium, high, custom
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum DefaultShelfLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case nearCursor, topLeft, topRight, bottomLeft, bottomRight, screenCenter
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nearCursor: "Near Cursor"
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        case .screenCenter: "Screen Center"
        }
    }
}

enum AppAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct AppPreferences: Codable, Equatable, Sendable {
    var shakeEnabled = true
    var shakeSensitivity: ShakeSensitivity = .medium
    var customShakeReversals = 3
    var customShakeWindow = 0.48
    var customShakeDistance = 135.0
    var defaultShelfLocation: DefaultShelfLocation = .nearCursor
    var ignoredBundleIdentifiers: [String] = []
    var alwaysCopyOutbound = false
    var keepShelfOpenAfterOutboundDrag = false
    var autoCloseEmptyShelf = false
    var shelvesAcrossSpaces = true
    var snapShelfPositions = true
    var showInstantActions = true
    var appearance: AppAppearance = .system
    var materialIntensity = 0.72
    var thumbnailSize = 72.0
    var reduceAnimations = false
    var launchAtLogin = false
    var notchDropEnabled = false
    var screenshotShelfEnabled = false
    var screenshotTextNoteEnabled = true
    var appendScreenshots = true
    var copyScreenshotToClipboard = false
    var screenshotDirectory: URL?
    var orbitEnabled = false
    var smartRoutingEnabled = true
    var destinationPreviewEnabled = true
    var workflowSuggestionsEnabled = true
    var privacyModeEnabled = false
    var privacyAutoClearMinutes = 0
    var privacyShieldEnabled = true
    var privacyShieldIncludesAddresses = false
    var ocrActionsEnabled = true
    var secureWorkStopsOnUnlock = true
    var historyLimit = 80

    init() {}

    private enum CodingKeys: String, CodingKey {
        case shakeEnabled, shakeSensitivity, customShakeReversals, customShakeWindow, customShakeDistance
        case defaultShelfLocation, ignoredBundleIdentifiers, alwaysCopyOutbound, keepShelfOpenAfterOutboundDrag
        case autoCloseEmptyShelf, shelvesAcrossSpaces, snapShelfPositions, showInstantActions
        case appearance, materialIntensity, thumbnailSize, reduceAnimations, launchAtLogin
        case notchDropEnabled, screenshotShelfEnabled, screenshotTextNoteEnabled, appendScreenshots
        case copyScreenshotToClipboard, screenshotDirectory
        case orbitEnabled, smartRoutingEnabled, destinationPreviewEnabled, workflowSuggestionsEnabled
        case privacyModeEnabled, privacyAutoClearMinutes, privacyShieldEnabled
        case privacyShieldIncludesAddresses, ocrActionsEnabled, secureWorkStopsOnUnlock, historyLimit
    }

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        shakeEnabled = try values.decodeIfPresent(Bool.self, forKey: .shakeEnabled) ?? shakeEnabled
        shakeSensitivity = try values.decodeIfPresent(ShakeSensitivity.self, forKey: .shakeSensitivity) ?? shakeSensitivity
        customShakeReversals = try values.decodeIfPresent(Int.self, forKey: .customShakeReversals) ?? customShakeReversals
        customShakeWindow = try values.decodeIfPresent(Double.self, forKey: .customShakeWindow) ?? customShakeWindow
        customShakeDistance = try values.decodeIfPresent(Double.self, forKey: .customShakeDistance) ?? customShakeDistance
        defaultShelfLocation = try values.decodeIfPresent(DefaultShelfLocation.self, forKey: .defaultShelfLocation) ?? defaultShelfLocation
        ignoredBundleIdentifiers = try values.decodeIfPresent([String].self, forKey: .ignoredBundleIdentifiers) ?? ignoredBundleIdentifiers
        alwaysCopyOutbound = try values.decodeIfPresent(Bool.self, forKey: .alwaysCopyOutbound) ?? alwaysCopyOutbound
        keepShelfOpenAfterOutboundDrag = try values.decodeIfPresent(Bool.self, forKey: .keepShelfOpenAfterOutboundDrag) ?? keepShelfOpenAfterOutboundDrag
        autoCloseEmptyShelf = try values.decodeIfPresent(Bool.self, forKey: .autoCloseEmptyShelf) ?? autoCloseEmptyShelf
        shelvesAcrossSpaces = try values.decodeIfPresent(Bool.self, forKey: .shelvesAcrossSpaces) ?? shelvesAcrossSpaces
        snapShelfPositions = try values.decodeIfPresent(Bool.self, forKey: .snapShelfPositions) ?? snapShelfPositions
        showInstantActions = try values.decodeIfPresent(Bool.self, forKey: .showInstantActions) ?? showInstantActions
        appearance = try values.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? appearance
        materialIntensity = try values.decodeIfPresent(Double.self, forKey: .materialIntensity) ?? materialIntensity
        thumbnailSize = try values.decodeIfPresent(Double.self, forKey: .thumbnailSize) ?? thumbnailSize
        reduceAnimations = try values.decodeIfPresent(Bool.self, forKey: .reduceAnimations) ?? reduceAnimations
        launchAtLogin = try values.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? launchAtLogin
        notchDropEnabled = try values.decodeIfPresent(Bool.self, forKey: .notchDropEnabled) ?? notchDropEnabled
        screenshotShelfEnabled = try values.decodeIfPresent(Bool.self, forKey: .screenshotShelfEnabled) ?? screenshotShelfEnabled
        screenshotTextNoteEnabled = try values.decodeIfPresent(Bool.self, forKey: .screenshotTextNoteEnabled) ?? screenshotTextNoteEnabled
        appendScreenshots = try values.decodeIfPresent(Bool.self, forKey: .appendScreenshots) ?? appendScreenshots
        copyScreenshotToClipboard = try values.decodeIfPresent(Bool.self, forKey: .copyScreenshotToClipboard) ?? copyScreenshotToClipboard
        screenshotDirectory = try values.decodeIfPresent(URL.self, forKey: .screenshotDirectory)
        orbitEnabled = try values.decodeIfPresent(Bool.self, forKey: .orbitEnabled) ?? orbitEnabled
        smartRoutingEnabled = try values.decodeIfPresent(Bool.self, forKey: .smartRoutingEnabled) ?? smartRoutingEnabled
        destinationPreviewEnabled = try values.decodeIfPresent(Bool.self, forKey: .destinationPreviewEnabled) ?? destinationPreviewEnabled
        workflowSuggestionsEnabled = try values.decodeIfPresent(Bool.self, forKey: .workflowSuggestionsEnabled) ?? workflowSuggestionsEnabled
        privacyModeEnabled = try values.decodeIfPresent(Bool.self, forKey: .privacyModeEnabled) ?? privacyModeEnabled
        privacyAutoClearMinutes = try values.decodeIfPresent(Int.self, forKey: .privacyAutoClearMinutes) ?? privacyAutoClearMinutes
        privacyShieldEnabled = try values.decodeIfPresent(Bool.self, forKey: .privacyShieldEnabled) ?? privacyShieldEnabled
        privacyShieldIncludesAddresses = try values.decodeIfPresent(Bool.self, forKey: .privacyShieldIncludesAddresses) ?? privacyShieldIncludesAddresses
        ocrActionsEnabled = try values.decodeIfPresent(Bool.self, forKey: .ocrActionsEnabled) ?? ocrActionsEnabled
        secureWorkStopsOnUnlock = try values.decodeIfPresent(Bool.self, forKey: .secureWorkStopsOnUnlock) ?? secureWorkStopsOnUnlock
        historyLimit = try values.decodeIfPresent(Int.self, forKey: .historyLimit) ?? historyLimit
    }
}

@MainActor
final class PreferencesStore: ObservableObject {
    @Published var value: AppPreferences {
        didSet { save() }
    }

    private let defaults: UserDefaults
    private let key = "GrorPo.AppPreferences.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            value = decoded
        } else {
            value = AppPreferences()
        }
        applyAppearance()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
        applyAppearance()
    }

    private func applyAppearance() {
        NSApp?.appearance = switch value.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
