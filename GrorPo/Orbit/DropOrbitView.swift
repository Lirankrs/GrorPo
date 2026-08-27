import AppKit
import SwiftUI

struct DropOrbitView: View {
  let shelfID: UUID
  @ObservedObject var manager: ShelfManager
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var selectedIntent: OrbitIntent { manager.orbitIntent(for: shelfID) }
  private var preview: OrbitDropPreview { manager.orbitPreview(for: shelfID) }
  private var isTargeted: Bool { manager.dropTargetedShelfIDs.contains(shelfID) }
  private var reduceMotion: Bool {
    systemReduceMotion || manager.preferences.value.reduceAnimations
  }
  private var destination: DestinationProfile? {
    manager.recommendedDestination(for: shelfID, preview: preview)
  }

  var body: some View {
    GeometryReader { geometry in
      ZStack {
        if reduceTransparency {
          RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor))
        }

        orbitPaths(in: geometry.size)

        node(for: .transform, detail: transformDetail)
          .position(x: geometry.size.width / 2, y: 50)

        node(for: .keep, detail: "Temporary Pocket")
          .position(x: 65, y: geometry.size.height - 54)

        node(for: .route, detail: destination?.title ?? "Choose destination")
          .position(x: geometry.size.width - 65, y: geometry.size.height - 54)

        centerStack
          .position(x: geometry.size.width / 2, y: geometry.size.height / 2 + 10)

        Button("Close", systemImage: "xmark.circle.fill") { manager.closeShelf(shelfID) }
          .labelStyle(.iconOnly)
          .buttonStyle(.plain)
          .foregroundStyle(.secondary)
          .position(x: geometry.size.width - 18, y: 18)
          .help("Close Orbit")
      }
      .contentShape(Rectangle())
    }
    .padding(6)
    .overlay {
      RoundedRectangle(cornerRadius: 30, style: .continuous)
        .strokeBorder(
          Color.accentColor.opacity(isTargeted ? 0.58 : 0.18), lineWidth: isTargeted ? 1.6 : 0.7)
    }
    .animation(
      reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: selectedIntent
    )
    .animation(
      reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.86), value: isTargeted
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Drop Orbit. Keep, transform, or route dragged items.")
  }

  private func orbitPaths(in size: CGSize) -> some View {
    Canvas { context, canvasSize in
      let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2 + 10)
      let destinations = [
        CGPoint(x: canvasSize.width / 2, y: 50),
        CGPoint(x: 65, y: canvasSize.height - 54),
        CGPoint(x: canvasSize.width - 65, y: canvasSize.height - 54),
      ]
      for destination in destinations {
        var path = Path()
        path.move(to: center)
        path.addLine(to: destination)
        context.stroke(
          path,
          with: .color(Color.secondary.opacity(isTargeted ? 0.20 : 0.10)),
          style: StrokeStyle(lineWidth: 1, dash: [3, 5])
        )
      }
    }
    .accessibilityHidden(true)
  }

  private func node(for intent: OrbitIntent, detail: String) -> some View {
    let selected = selectedIntent == intent && isTargeted
    return Button {
      manager.setOrbitDropState(shelfID: shelfID, intent: intent, preview: preview)
    } label: {
      VStack(spacing: 3) {
        Image(systemName: intent.symbolName)
          .font(.system(size: 19, weight: .semibold))
          .symbolRenderingMode(.hierarchical)
        Text(intent.title)
          .font(.caption.weight(.semibold))
        Text(detail)
          .font(.system(size: 9))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(width: 94, height: 62)
      .background(
        selected
          ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor).opacity(0.92),
        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .strokeBorder(
            selected ? Color.accentColor : Color.secondary.opacity(0.14),
            lineWidth: selected ? 1.5 : 0.6)
      }
      .scaleEffect(selected && !reduceMotion ? 1.08 : 1)
      .shadow(color: .black.opacity(selected ? 0.14 : 0.07), radius: selected ? 10 : 5, y: 3)
    }
    .buttonStyle(.plain)
    .help("\(intent.title): \(detail)")
    .accessibilityLabel("\(intent.title), \(detail)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var centerStack: some View {
    VStack(spacing: 7) {
      ZStack {
        ForEach(0..<min(3, max(1, preview.itemCount)), id: \.self) { index in
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
              index == 0 ? Color.accentColor : Color(nsColor: .controlAccentColor).opacity(0.58)
            )
            .frame(width: 54, height: 54)
            .rotationEffect(.degrees(Double(index - 1) * 8))
            .offset(x: CGFloat(index - 1) * 7, y: CGFloat(index) * -2)
            .opacity(index == 0 ? 0.95 : 0.48)
        }
        Image(systemName: preview.containsImages ? "photo.on.rectangle.angled" : "doc.on.doc.fill")
          .font(.system(size: 22, weight: .medium))
          .foregroundStyle(.white)
      }
      .scaleEffect(isTargeted && !reduceMotion ? 1.05 : 1)

      Text(isTargeted ? activeSummary : "Drop into the Orbit")
        .font(.system(.caption, design: .rounded, weight: .semibold))
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .frame(width: 150)

      if !isTargeted {
        Text("Keep · Transform · Route")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(isTargeted ? activeSummary : "Drop dragged items into the Orbit")
  }

  private var activeSummary: String {
    switch selectedIntent {
    case .keep:
      "Keep \(preview.itemDescription)"
    case .transform:
      preview.containsImages
        ? "Resize and package \(preview.itemDescription)" : "Archive \(preview.itemDescription)"
    case .route:
      if manager.preferences.value.destinationPreviewEnabled {
        "Copy \(preview.itemDescription) to \(destination?.title ?? "a destination")\(collisionSuffix)"
      } else {
        "Route \(preview.itemDescription)"
      }
    }
  }

  private var transformDetail: String {
    preview.containsImages ? "Resize + ZIP" : "Smart action"
  }

  private var collisionSuffix: String {
    guard let folder = destination?.resolvedURL else { return "" }
    let collisions = preview.sourceURLs.filter {
      FileManager.default.fileExists(
        atPath: folder.appendingPathComponent($0.lastPathComponent).path)
    }.count
    guard collisions > 0 else { return "" }
    return " · \(collisions) renamed"
  }
}
