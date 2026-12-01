import XCTest
import UIKit
@testable import Demo

@MainActor
final class RoomLobbyLayoutTests: XCTestCase {
    func testFoldedBookAndTabletopKeepMenuAndListInOnePane() {
        let book = CGRect(x: 0, y: 0, width: 951, height: 669)
        let spine = CGRect(x: 460, y: 0, width: 15, height: 669)
        XCTAssertEqual(RoomLobbyLayout.viewport(in: book, divisions: [spine]),
                       CGRect(x: 475, y: 0, width: 476, height: 669))
        let tabletop = CGRect(x: 0, y: 0, width: 669, height: 951)
        let fold = CGRect(x: 0, y: 470, width: 669, height: 11)
        XCTAssertEqual(RoomLobbyLayout.viewport(in: tabletop, divisions: [fold]),
                       CGRect(x: 0, y: 0, width: 669, height: 470))
        XCTAssertEqual(RoomLobbyLayout.viewport(in: book, divisions: []), book)
    }

    func testVisibleRoomRowsReflowAsTheSameContainerResizes() async throws {
        let lobby = RoomLobbyViewController()
        let window = try makeVisibleTestWindow(rootViewController: lobby, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        let sizes = [(390, 844, 1), (874, 402, 2), (834, 1194, 2), (1194, 834, 3),
                     (540, 720, 1), (951, 669, 2), (476, 669, 1), (320, 568, 1)]
        for (width, height, columns) in sizes {
            window.frame.size = CGSize(width: width, height: height)
            lobby.view.frame = window.bounds
            window.setNeedsLayout()
            window.layoutIfNeeded()
            let settled = await waitForCondition {
                lobby.view.layoutIfNeeded()
                guard let list = lobby.view.allSubviews(of: UICollectionView.self)
                    .first(where: { $0.accessibilityIdentifier == "liveRoom.lobby.list.discover" }) else { return false }
                list.layoutIfNeeded()
                guard abs(list.bounds.width - CGFloat(width)) < 1,
                      list.numberOfSections > 1, list.numberOfItems(inSection: 1) == 15 else { return false }
                let first = (0...columns).compactMap {
                    list.collectionViewLayout.layoutAttributesForItem(at: IndexPath(item: $0, section: 1))?.frame
                }
                return first.count == columns + 1 && first[0].width > 0
                    && abs(first[columns - 1].minY - first[0].minY) < 1
                    && first[columns].minY >= first[0].maxY - 1
                    && first.allSatisfy { $0.minX >= 0 && $0.maxX <= list.bounds.width + 1 }
            }
            XCTAssertTrue(settled, "Room grid at " + String(width) + " × " + String(height))
        }
        XCTAssertEqual(RoomLobbyLayout.columns(width: 1194, category: .accessibilityExtraExtraExtraLarge), 1)
    }
}
