import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ScreenshotTextNoteWindowController: NSWindowController, NSWindowDelegate {
    let id: UUID
    private let onClose: @MainActor (UUID) -> Void

    init(
        id: UUID,
        screenshotURL: URL,
        recognizedResult: ScreenshotOCRResult,
        privacyShieldEnabled: Bool,
        privacyShieldIncludesAddresses: Bool,
        ocrActionsEnabled: Bool,
        onAddToPocket: @escaping @MainActor (String) throws -> Void,
        onClose: @escaping @MainActor (UUID) -> Void
    ) {
        self.id = id
        self.onClose = onClose
        let windowSize = CGSize(width: 620, height: 500)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: windowSize),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Screenshot Text"
        window.toolbarStyle = .unifiedCompact
        window.minSize = CGSize(width: 540, height: 410)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: ScreenshotTextNoteView(
            screenshotURL: screenshotURL,
            screenshotImage: NSImage(contentsOf: screenshotURL),
            initialText: recognizedResult.text,
            sensitiveRegions: recognizedResult.sensitiveRegions,
            privacyShieldEnabled: privacyShieldEnabled,
            privacyShieldIncludesAddresses: privacyShieldIncludesAddresses,
            ocrActionsEnabled: ocrActionsEnabled,
            onSave: { text, isProtected in
                try Self.save(text: text, sourceURL: screenshotURL, isProtected: isProtected)
            },
            onExportProtectedImage: { regions in
                try await Self.saveProtectedScreenshot(sourceURL: screenshotURL, regions: regions)
            },
            onAddToPocket: onAddToPocket
        ))

        let screen = ScreenGeometry.screen(containing: NSEvent.mouseLocation)
        let visible = screen.visibleFrame
        window.setFrameOrigin(CGPoint(
            x: visible.maxX - windowSize.width - 20,
            y: visible.maxY - windowSize.height - 20
        ))
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func windowWillClose(_ notification: Notification) { onClose(id) }

    private static func save(text: String, sourceURL: URL, isProtected: Bool) throws -> URL {
        let normalized = ScreenshotTextRecognition.normalized(text)
        guard !normalized.isEmpty else { throw ScreenshotTextNoteError.emptyNote }
        let panel = NSSavePanel()
        panel.title = "Save Screenshot Text"
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = FilenameUtilities.sanitized(
            "\(sourceURL.deletingPathExtension().lastPathComponent) \(isProtected ? "Protected " : "")Text.txt"
        )
        guard panel.runModal() == .OK, let destination = panel.url else {
            throw CocoaError(.userCancelled)
        }
        try Data(normalized.utf8).write(to: destination, options: .atomic)
        return destination
    }

    private static func saveProtectedScreenshot(sourceURL: URL, regions: [CGRect]) async throws -> URL {
        guard !regions.isEmpty else { throw CocoaError(.validationMissingMandatoryProperty) }
        let panel = NSSavePanel()
        panel.title = "Export Protected Screenshot"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = FilenameUtilities.sanitized(
            "\(sourceURL.deletingPathExtension().lastPathComponent) Protected.png"
        )
        guard panel.runModal() == .OK, let destination = panel.url else {
            throw CocoaError(.userCancelled)
        }
        return try await PrivacyShieldImageRedactor.writeProtectedPNG(
            sourceURL: sourceURL,
            normalizedRegions: regions,
            destinationURL: destination
        )
    }
}

private struct ScreenshotTextNoteView: View {
    let screenshotURL: URL
    let screenshotImage: NSImage?
    let sensitiveRegions: [RecognizedSensitiveRegion]
    let privacyShieldIncludesAddresses: Bool
    let ocrActionsEnabled: Bool
    let onSave: @MainActor (String, Bool) throws -> URL
    let onExportProtectedImage: @MainActor ([CGRect]) async throws -> URL
    let onAddToPocket: @MainActor (String) throws -> Void

    @State private var text: String
    @State private var shieldActive: Bool
    @State private var isExportingProtectedImage = false
    @State private var feedback: Feedback?
    @State private var lastPocketedText: String?
    @FocusState private var noteIsFocused: Bool

    init(
        screenshotURL: URL,
        screenshotImage: NSImage?,
        initialText: String,
        sensitiveRegions: [RecognizedSensitiveRegion],
        privacyShieldEnabled: Bool,
        privacyShieldIncludesAddresses: Bool,
        ocrActionsEnabled: Bool,
        onSave: @escaping @MainActor (String, Bool) throws -> URL,
        onExportProtectedImage: @escaping @MainActor ([CGRect]) async throws -> URL,
        onAddToPocket: @escaping @MainActor (String) throws -> Void
    ) {
        self.screenshotURL = screenshotURL
        self.screenshotImage = screenshotImage
        self.sensitiveRegions = sensitiveRegions
        self.privacyShieldIncludesAddresses = privacyShieldIncludesAddresses
        self.ocrActionsEnabled = ocrActionsEnabled
        self.onSave = onSave
        self.onExportProtectedImage = onExportProtectedImage
        self.onAddToPocket = onAddToPocket
        _text = State(initialValue: initialText)
        _shieldActive = State(initialValue: privacyShieldEnabled)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            privacyBar
            Divider()
            noteEditor
            if ocrActionsEnabled, !ocrActions.isEmpty {
                Divider()
                ocrActionsBar
            }
            Divider()
            actionBar
        }
        .frame(minWidth: 540, minHeight: 410)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { noteIsFocused = true }
    }

    private var header: some View {
        HStack(spacing: 11) {
            Group {
                if let screenshotImage {
                    Image(nsImage: screenshotImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 58, height: 44)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("Original screenshot")

            VStack(alignment: .leading, spacing: 3) {
                Text("Text found in your screenshot")
                    .font(.headline)
                Text(screenshotURL.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Label("On-device", systemImage: "checkmark.shield")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .help("Text recognition runs privately on this Mac")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var findings: [SensitiveFinding] {
        PrivacyShield.findings(in: text, includeAddresses: privacyShieldIncludesAddresses)
    }

    private var protectedText: String {
        guard shieldActive else { return text }
        return PrivacyShield.protectedText(text, findings: findings)
    }

    private var protectedRegions: [CGRect] {
        sensitiveRegions.compactMap { region in
            guard privacyShieldIncludesAddresses || region.kind != .address else { return nil }
            return region.normalizedBoundingBox
        }
    }

    private var ocrActions: [OCRAction] { OCRActionDetector.actions(in: text) }

    private var privacyBar: some View {
        HStack(spacing: 10) {
            Image(systemName: findings.isEmpty ? "checkmark.shield" : "exclamationmark.shield.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(findings.isEmpty ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(findings.isEmpty ? "Privacy Shield ready" : "Privacy Shield found \(findings.count) sensitive item\(findings.count == 1 ? "" : "s")")
                    .font(.subheadline.weight(.semibold))
                Text(shieldActive
                     ? "Copy, Save, and Add to Pocket use protected text."
                     : "Protection is off for this note.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .help(PrivacyShield.summary(findings))
            Spacer(minLength: 8)
            if !protectedRegions.isEmpty {
                Button("Protected PNG…", systemImage: "photo.badge.shield.checkmark") {
                    exportProtectedImage()
                }
                .controlSize(.small)
                .disabled(!shieldActive || isExportingProtectedImage)
                .help("Export a new PNG with detected sensitive regions permanently covered. The original is unchanged.")
            }
            Toggle("Protect", isOn: $shieldActive)
                .toggleStyle(.switch)
                .labelsHidden()
                .help("Protect text copied, saved, or added to a Pocket")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(findings.isEmpty ? Color.clear : Color.orange.opacity(0.06))
    }

    private var noteEditor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("Edit or add a note…")
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 13)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.body)
                .textEditorStyle(.plain)
                .scrollContentBackground(.hidden)
                .padding(9)
                .focused($noteIsFocused)
                .accessibilityLabel("Editable screenshot text")
                .onChange(of: text) { _, _ in feedback = nil }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var ocrActionsBar: some View {
        HStack(spacing: 9) {
            Label("Actions", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(ocrActions.prefix(8)) { action in
                        Button(action.kind.title, systemImage: action.kind.symbol) {
                            perform(action)
                        }
                        .controlSize(.small)
                        .help(action.detail)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if let feedback {
                Label(feedback.message, systemImage: feedback.symbol)
                    .foregroundStyle(feedback.isError ? Color.red : Color.secondary)
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Text("\(text.count) characters")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 6)
            Button(shieldActive && !findings.isEmpty ? "Copy Protected" : "Copy", systemImage: "doc.on.doc") { copyAll() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(text.isEmpty)
            Button("Save…", systemImage: "square.and.arrow.down") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(text.isEmpty)
            Button(
                lastPocketedText == protectedText ? "Added" : "Add to Pocket",
                systemImage: lastPocketedText == protectedText ? "checkmark" : "shippingbox"
            ) { addToPocket() }
                .buttonStyle(.borderedProminent)
                .disabled(!ScreenshotTextRecognition.isMeaningful(protectedText) || lastPocketedText == protectedText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(protectedText, forType: .string)
        feedback = .success(shieldActive && !findings.isEmpty ? "Protected text copied" : "Copied")
    }

    private func save() {
        do {
            let destination = try onSave(protectedText, shieldActive && !findings.isEmpty)
            feedback = .success("Saved as \(destination.lastPathComponent)")
        } catch let error as CocoaError where error.code == .userCancelled {
            return
        } catch {
            feedback = .error(error.localizedDescription)
        }
    }

    private func addToPocket() {
        do {
            try onAddToPocket(protectedText)
            lastPocketedText = protectedText
            feedback = .success(shieldActive && !findings.isEmpty ? "Protected text added to Pocket" : "Added to Pocket")
        } catch {
            feedback = .error(error.localizedDescription)
        }
    }

    private func exportProtectedImage() {
        guard !protectedRegions.isEmpty else { return }
        isExportingProtectedImage = true
        feedback = nil
        Task { @MainActor in
            defer { isExportingProtectedImage = false }
            do {
                let destination = try await onExportProtectedImage(protectedRegions)
                feedback = .success("Exported \(destination.lastPathComponent)")
            } catch let error as CocoaError where error.code == .userCancelled {
                return
            } catch {
                feedback = .error(error.localizedDescription)
            }
        }
    }

    private func perform(_ action: OCRAction) {
        do {
            let resolvedAction: OCRAction
            if shieldActive && action.kind == .copyCode {
                resolvedAction = OCRAction(kind: action.kind, payload: protectedText, detail: action.detail)
            } else if shieldActive && action.kind == .copyTableCSV,
                      let protectedCSV = OCRActionDetector.tableCSV(from: protectedText) {
                resolvedAction = OCRAction(kind: action.kind, payload: protectedCSV, detail: action.detail)
            } else {
                resolvedAction = action
            }
            feedback = .success(try OCRActionHandler.perform(resolvedAction))
        } catch {
            feedback = .error(error.localizedDescription)
        }
    }

    private struct Feedback {
        let message: String
        let symbol: String
        let isError: Bool

        static func success(_ message: String) -> Self {
            Self(message: message, symbol: "checkmark.circle", isError: false)
        }

        static func error(_ message: String) -> Self {
            Self(message: message, symbol: "exclamationmark.triangle", isError: true)
        }
    }
}
