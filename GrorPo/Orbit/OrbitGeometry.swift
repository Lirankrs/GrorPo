import CoreGraphics

enum OrbitGeometry {
  static func intent(at point: CGPoint, in bounds: CGRect) -> OrbitIntent {
    guard bounds.width > 0, bounds.height > 0 else { return .keep }
    let anchors: [(OrbitIntent, CGPoint)] = [
      (.transform, CGPoint(x: bounds.midX, y: bounds.maxY - 50)),
      (.keep, CGPoint(x: bounds.minX + 65, y: bounds.minY + 54)),
      (.route, CGPoint(x: bounds.maxX - 65, y: bounds.minY + 54)),
    ]
    return anchors.min { lhs, rhs in
      distanceSquared(point, lhs.1) < distanceSquared(point, rhs.1)
    }?.0 ?? .keep
  }

  private static func distanceSquared(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
    let x = lhs.x - rhs.x
    let y = lhs.y - rhs.y
    return x * x + y * y
  }
}
