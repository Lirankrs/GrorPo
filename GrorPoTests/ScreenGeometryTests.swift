import AppKit
import XCTest
@testable import GrorPo

final class ScreenGeometryTests: XCTestCase {
    func testShelfPointCodableRoundTrip() throws {
        let point = ShelfPoint(x: 120.5, y: -40.25)
        XCTAssertEqual(try JSONDecoder().decode(ShelfPoint.self, from: JSONEncoder().encode(point)), point)
    }

    func testShelfDisplayTitleUsesItemCount() {
        let items = (0..<3).map { index in
            ShelfItem(kind: .localFile, displayName: "File \(index)")
        }
        let shelf = Shelf(title: "New Shelf", position: ShelfPoint(x: 0, y: 0), items: items)
        XCTAssertEqual(shelf.displayTitle, "3 Items")
    }
}
