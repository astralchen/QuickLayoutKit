import XCTest
import StickyPagerKit
import UIKit
@testable import Demo

@MainActor
final class RoomLobbyLayoutTests: XCTestCase {
    func testHeaderTracksTheSelectedFeed() throws {
        let lobby = RoomLobbyViewController()
        let window = try makeVisibleTestWindow(rootViewController: lobby)
        defer { window.isHidden = true }
        let pager = try XCTUnwrap(lobby.children.compactMap { $0 as? TabPageViewController }.first)
        let bar = try XCTUnwrap(pager.bars.first)
        for (index, feed) in [(0, "discover"), (1, "following"), (0, "discover")] {
            pager.setSelectedIndex(index, animated: false)
            let list = try XCTUnwrap(pager.selectedViewController?.contentScrollView(for: .top))
            XCTAssertEqual(list.accessibilityIdentifier, "liveRoom.lobby.list." + feed)
            XCTAssertTrue(lobby.contentScrollView(for: .top) === list)
            if #available(iOS 26.0, *) {
                let edge = try XCTUnwrap(bar.interactions.compactMap { $0 as? UIScrollEdgeElementContainerInteraction }.first)
                let indicator = try XCTUnwrap(bar.indicatorView)
                let glass = try XCTUnwrap(indicator.subviews.compactMap { $0 as? UIVisualEffectView }.first)
                XCTAssertTrue(glass.effect is UIGlassEffect)
                let pixel = 1 / window.traitCollection.displayScale
                XCTAssertEqual(glass.frame.origin, indicator.bounds.origin)
                XCTAssertEqual(glass.frame.width, indicator.bounds.width, accuracy: pixel)
                XCTAssertEqual(glass.frame.height, indicator.bounds.height, accuracy: pixel)
                let button = try XCTUnwrap(bar.allSubviews(of: UIButton.self).first { $0.accessibilityIdentifier == "tab." + String(index) })
                XCTAssertEqual(indicator.convert(indicator.bounds, to: bar).midX,
                               button.convert(button.bounds, to: bar).midX, accuracy: 1)
                XCTAssertEqual(edge.edge, .top)
                XCTAssertTrue(edge.scrollView === list)
                XCTAssertEqual(list.topEdgeEffect.style, .hard)
            } else {
                XCTAssertNotNil(lobby.navigationItem.scrollEdgeAppearance)
                XCTAssertEqual(lobby.navigationItem.standardAppearance?.shadowColor, .clear)
            }
        }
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
            let pager = try XCTUnwrap(lobby.children.compactMap { $0 as? TabPageViewController }.first)
            XCTAssertEqual(pager.view.convert(pager.view.bounds, to: lobby.view), lobby.view.bounds)
            XCTAssertTrue(settled, "Room grid at " + String(width) + " × " + String(height))
        }
        XCTAssertEqual(RoomLobbyLayout.columns(width: 1194, category: .accessibilityExtraExtraExtraLarge), 1)
    }
}
