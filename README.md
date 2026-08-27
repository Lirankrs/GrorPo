# GrorPo

**Drag it in. Drop it anywhere.**

<p align="center">
  <img src="GrorPo/Resources/Brand/GrorPoIcon.png" width="180" alt="GrorPo app icon">
</p>

GrorPo is a native, local-first macOS menu-bar utility for temporarily holding files and moving them between workflows. Start a normal drag, shake the pointer, and one compact **Drop Pocket** appears beside it. Release anywhere inside the Pocket—there are no branches, radial choices, or pre-drop decisions.

It is written in Swift 6 with SwiftUI and AppKit, targets macOS 15+, and uses no web view, analytics SDK, or account.

[Privacy](PRIVACY.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

## What is included

- A single, clear Drop Pocket that references originals without moving or duplicating them.
- A compact menu-bar control center with live CPU, GPU, and battery status.
- Keep Awake for 30 minutes, 1 hour, 2 hours, or indefinitely, with an optional keep-display-awake mode.
- Secure Work Mode keeps long-running Claude, Codex, Cursor, terminal, and IDE tasks awake while locking the real macOS session behind the user's password or Touch ID.
- A manual latency, download, and upload speed test using Cloudflare’s public speed endpoints.
- Multiple, pinned, parked, recent, private, and edge-docked Pockets.
- Native inbound/outbound drag-and-drop, visible Finder fallback, Quick Look, Share, ZIP with a chosen name/location, image resize/conversion, and on-device Vision OCR.
- Clipboard Pockets for files, images, URLs, plain text, and rich text.
- Optional Screenshot Text Notes: a new screenshot containing meaningful text opens beside an editable OCR note with Privacy Shield, protected PNG export, contextual OCR actions, Copy, Save TXT, and Add to Pocket.
- Pocket Library with history, safe Undo, Recipes, destinations, workflow suggestions, and Smart Collections.
- Optional menu-bar and MacBook-notch drop targets, screenshot collection, folder rules, custom scripts, and Launch at Login.
- VoiceOver labels plus system Reduce Motion and Reduce Transparency support.

## Build and run

Requirements: Xcode 26 or newer, Swift 6, Apple Silicon, and macOS 15 or newer.

1. Open `GrorPo.xcodeproj` in Xcode.
2. Select the **GrorPo** scheme and **My Mac**.
3. Build and run with **⌘R**.

From Terminal:

```sh
xcodebuild \
  -project GrorPo.xcodeproj \
  -scheme GrorPo \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath work/DerivedData \
  build

open work/DerivedData/Build/Products/Debug/GrorPo.app
```

GrorPo is an `LSUIElement` menu-bar app, so it does not remain in the Dock.

To create a local ad-hoc signed release archive:

```sh
make package
```

The archive is written to `artifacts/` and is intentionally ignored by Git. Public distribution still requires a Developer ID certificate and Apple notarization.

## Everyday use

1. Start dragging one or more files in Finder.
2. Move the pointer left–right–left–right while keeping the mouse button down.
3. Release anywhere inside the Drop Pocket. A Pocket containing dropped files pins itself automatically.
4. Drag Pocket contents out later, click **ZIP…** to choose an archive name and location, use a Pocket command, or choose **Continue Later**.

You can also drop content directly onto the menu-bar Pocket icon. Clicking that icon opens the control center.

| Shortcut | Action |
| --- | --- |
| ⌥⇧Space | Open a Drop Pocket at the pointer |
| ⌥⇧A | Create a Pocket from the clipboard |
| ⌥⇧S | Show all open Pockets |
| ⌥⇧P | Resume the latest parked Pocket |
| ⌥⇧H | Toggle global Privacy Mode |
| ⌥⇧L | Lock & Keep Working with Secure Work Mode |
| ⌥⌘Z | Undo the latest safe GrorPo operation |
| Space | Quick Look the active Pocket |
| ⌘K | Open Pocket Commands |

## Menu-bar control center

- **Mac:** live aggregate CPU load, IORegistry GPU load where the hardware exposes it, and battery percentage/status.
- **Secure:** combines Keep Awake with the real macOS Lock Screen. The first one-click lock asks for Accessibility permission so GrorPo can send Apple's Control-Command-Q lock shortcut; GrorPo never sees or stores a password.
- **Keep Awake:** creates a native IOKit power assertion and releases it when disabled, expired, or the app quits. Normal lid-close, thermal, and critical-battery safety still applies.
- **Speed:** runs only after an explicit click. One test transfers about 10 MB down and 2 MB up, plus three zero-byte latency probes.
- **Pockets:** opens recent Pockets, creates a new one, closes all, or opens the Pocket Library.

## Screenshot Text Notes

Screenshot Text Pop-up is enabled by default and can be toggled directly in the menu-bar control center or in **Settings → Smart Collections**. Choose the macOS screenshot folder in Settings if it is not the Desktop. GrorPo performs multilingual OCR locally with Apple Vision and opens an editable note only when meaningful text is found.

Privacy Shield detects secrets and API keys, payment cards, valid IBANs and Israeli ID numbers, email addresses, and phone numbers. Street-address protection is optional. When protection is on, **Copy**, **Save…**, and **Add to Pocket** use redacted text. **Protected PNG…** creates a new image with detected sensitive regions permanently covered; the original screenshot is never modified.

OCR Actions are generated locally for web links, email addresses, phone numbers, postal addresses, dates, tables, and code. Actions can open Safari, Mail, Maps, or an `.ics` event in Calendar, or copy CSV/code to the clipboard. Nothing is opened or transmitted until the user clicks an action.

## Secure Work Mode

Open the menu-bar panel and choose **Secure → Lock & Keep Working**, or press **⌥⇧L**. GrorPo starts the selected Keep Awake duration, allows the display to sleep, and invokes macOS's standard Lock Screen. Background agent and terminal processes remain in the signed-in session while the screen requires the user's normal password or Touch ID.

The MacBook lid must stay open. Apple documents that idle-sleep assertions do not override lid close, low battery, thermal protection, or a manual Sleep command. Secure Work Mode stops on unlock by default and restores the Keep Awake configuration that was active beforehand.

## Drag and file semantics

- Dropping into a Pocket stores references; it does not copy or move local source files.
- Transforms and Recipes create new outputs and keep originals unchanged unless the user explicitly runs a move step.
- Outbound drag advertises native copy, move, and link operations unless **Always Copy Items When Dragging Out** is enabled.
- Undo removes collected references or sends GrorPo-created copies to the Trash. It never deletes a moved original to imitate Undo.
- Clipboard text, browser images, and web links are materialized in a managed transient directory and pruned when no longer referenced.

## Permissions and privacy

- **Accessibility:** required only for Secure Work Mode's one-click Lock action, because macOS protects synthesized keyboard events. Gesture observation, OCR, Privacy Shield, and normal global hot keys do not need it.
- **Files and folders:** macOS may request access when a destination, Smart Collection, folder monitor, or script is configured. Persisted references use bookmarks where available.
- **Launch at Login:** registered only when enabled by the user.
- **Automation:** not used.
- **Network:** no analytics or background network activity. The only built-in network action is the user-initiated speed test, which connects to `speed.cloudflare.com`; that server can observe normal request metadata such as the client IP.

Scripts are disabled until explicitly added, display a security warning, and receive paths as discrete `Process` arguments rather than interpolated shell commands.

## Architecture

```text
GrorPoApp / AppDelegate
        │
   AppEnvironment
        ├── ShelfManager ── ShelfPanelController ── Drop Pocket
        │        ├── DropImporter / outbound NSDraggingSession
        │        ├── PersistenceStore / Pocket Library
        │        ├── WorkflowEngine / FileActionService
        │        └── Screenshot Text Note / Privacy Shield / OCR Actions
        ├── MenuBarController ── ControlCenterView
        │        ├── SystemMetricsMonitor (Mach + IOKit)
        │        ├── KeepAwakeController (IOPMAssertion)
        │        ├── SecureWorkModeController (macOS Lock Screen)
        │        └── InternetSpeedTestService (URLSession)
        ├── ShakeGestureMonitor / GlobalHotKeyCenter
        └── Folder / Screenshot / Smart Collection / Notch monitors
```

UI and lifecycle coordination stay on `MainActor`. File enumeration, imports, image work, processes, and thumbnails are asynchronous. Persistence uses versioned, atomically replaced JSON in Application Support; old archives and preferences decode with safe defaults.

## Tests

The suite contains 47 unit tests covering gesture false positives and cooldown, native outbound file-URL payloads, destination ranking, workflow suggestions, safe Undo, persistence and compatibility, missing references, screenshot OCR filtering/normalization, Privacy Shield detection and permanent PNG redaction, OCR action recognition, chosen-destination ZIP creation, collision-safe filenames, folder rules, live system-metric sampling, speed conversion, Keep Awake assertions/durations, and battery display formatting.

Live Finder drag sessions, WindowServer focus, Spaces, the notch target, physical multi-display changes, power assertions, and real network throughput still require manual smoke testing on target hardware.

## Known limits

- Local builds are ad-hoc signed for development and are not Developer ID–notarized distributions.
- GPU utilization is shown only when the Mac exposes `IOAccelerator` performance statistics; otherwise the UI clearly shows it as unavailable.
- Keep Awake does not override lid-close, thermal, or critical-battery protections.
- Secure Work Mode keeps the current user session running but does not make closing a MacBook lid safe or supported. One-click locking requires the user to grant Accessibility permission to this exact app build.
- A speed result is a short point-in-time sample, not a diagnostic guarantee from an ISP.
- Global shortcut defaults are fixed in this build.
- The notch target relies on public safe-area geometry because macOS exposes no dedicated public notch-frame API.

## Project layout

```text
GrorPo/
  App/                  lifecycle and dependency composition
  MenuBar/              status item and compact control center
  SystemUtilities/      metrics, Keep Awake, and speed test
  Shelf/                Pocket panels and drag logic
  Models/               Pockets, items, preferences, history, Recipes
  Dashboard/            Pocket Library
  GestureEngine/        shake recognition and event monitoring
  Services/             routing, suggestions, workflow execution
  FileActions/          ZIP, image, OCR, share, Finder, trash, scripts
  FolderMonitoring/     folder rules and Smart Collections
  ScreenshotMonitoring/ screenshot collection and editable OCR Notes
  Persistence/          versioned local archive
GrorPoTests/             47 unit tests
```

## License

GrorPo is available under the [MIT License](LICENSE).
