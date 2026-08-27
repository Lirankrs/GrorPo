import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class OnboardingWindowController: NSWindowController {
    init(preferences: PreferencesStore, shakeMonitor: ShakeGestureMonitor) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 660, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to GrorPo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.center()
        window.contentView = NSHostingView(rootView: OnboardingView(preferences: preferences, shakeMonitor: shakeMonitor) {
            UserDefaults.standard.set(true, forKey: "GrorPo.CompletedOnboarding")
            window.close()
        })
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}

private struct OnboardingView: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var shakeMonitor: ShakeGestureMonitor
    let finish: () -> Void
    @State private var page = 0
    @State private var launchAtLogin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch page {
                case 0: welcome
                case 1: interaction
                case 2: tryShake
                case 3: shortcuts
                default: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(36)
            .id(page)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))

            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { index in
                        Circle()
                            .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.25))
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                }
                Spacer()
                if page > 0 { Button("Back") { navigate(to: page - 1) } }
                Button(page == 4 ? "Start Using GrorPo" : "Continue") {
                    if page == 4 { complete() } else { navigate(to: page + 1) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(width: 660, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 108, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("GrorPo Pocket")
            Text("A simple place for every drag.")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text("Shake while dragging to open one Pocket, then release your files anywhere inside it.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
        }
    }

    private var interaction: some View {
        VStack(spacing: 22) {
            Text("One gesture. One clear drop.").font(.system(size: 28, weight: .bold, design: .rounded))
            HStack(spacing: 18) {
                onboardingStep(symbol: "doc.on.doc", title: "Drag Files", detail: "Start a normal Finder drag")
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                onboardingStep(symbol: "cursorarrow.motionlines", title: "Shake", detail: "Move left–right quickly")
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                onboardingStep(symbol: "shippingbox.fill", title: "Drop", detail: "Release into the Pocket")
            }
            Text("The Pocket keeps safe references. Your original files stay exactly where they are.")
                .foregroundStyle(.secondary)
        }
    }

    private var tryShake: some View {
        VStack(spacing: 20) {
            Image(systemName: shakeMonitor.debugState.score >= 1 ? "checkmark.circle.fill" : "cursorarrow.motionlines")
                .font(.system(size: 64))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(shakeMonitor.debugState.score >= 1 ? .green : .blue)
            Text("Try the shake gesture").font(.system(size: 28, weight: .bold, design: .rounded))
            Text(shakeFeedback)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
            ProgressView(value: shakeMonitor.debugState.score)
                .frame(width: 280)
            Text("Start dragging any file in Finder, then move the pointer left–right–left–right.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 430)
        }
    }

    private var shortcuts: some View {
        VStack(spacing: 20) {
            Text("Fast from the keyboard").font(.system(size: 28, weight: .bold, design: .rounded))
            VStack(spacing: 10) {
                shortcutRow("Open Drop Pocket", keys: "⌥ ⇧ Space")
                shortcutRow("Pocket from Clipboard", keys: "⌥ ⇧ A")
                shortcutRow("Show All Pockets", keys: "⌥ ⇧ S")
                shortcutRow("Resume Latest Pocket", keys: "⌥ ⇧ P")
                shortcutRow("Privacy Mode", keys: "⌥ ⇧ H")
                shortcutRow("Quick Look", keys: "Space")
                shortcutRow("Pocket Commands", keys: "⌘ K")
            }
            .frame(width: 390)
            Text("Global shortcuts use macOS hot keys and do not require Accessibility access.")
                .foregroundStyle(.secondary)
        }
    }

    private var ready: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.blue)
            Text("Your Drop Pocket is ready.").font(.system(size: 30, weight: .bold, design: .rounded))
            Toggle("Launch GrorPo at Login", isOn: $launchAtLogin)
                .toggleStyle(.switch)
            Text("Use the Pocket icon in the menu bar for Mac status, Keep Awake, an internet speed test, and your recent Pockets.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
        }
    }

    private func onboardingStep(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.blue)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(width: 135, height: 125)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func shortcutRow(_ title: String, keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(.body, design: .monospaced, weight: .medium))
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private var shakeFeedback: String {
        let state = shakeMonitor.debugState
        if state.score >= 1 { return "Pocket opened ✓" }
        if state.directionReversals >= 2 || state.score > 0.55 { return "Almost there…" }
        if state.sampleCount > 2 { return "Movement detected…" }
        return "Waiting for movement…"
    }

    private func navigate(to newPage: Int) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.9)) { page = newPage }
    }

    private func complete() {
        if launchAtLogin {
            try? SMAppService.mainApp.register()
            preferences.value.launchAtLogin = true
        }
        finish()
    }
}
