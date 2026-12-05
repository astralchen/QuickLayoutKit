import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
struct LiquidGlassAlbumLayoutTests {
    @Test func usesArrangementForBookAndTabletopDivisions() {
        let bounds = CGRect(x: 0, y: 0, width: 760, height: 600)
        for cut in [CGRect(x: 310, y: -20, width: 14, height: 680),
                    CGRect(x: -20, y: 254, width: 820, height: 18)] {
            #expect(AlbumPageLayout.resolve(size: bounds.size, divisions: [cut], largeText: true) == .divided)
        }
        let edge = CGRect(x: 28, y: 0, width: 12, height: 600)
        #expect(AlbumPageLayout.resolve(size: bounds.size, divisions: [edge], largeText: false)
            == .stacked(CGRect(x: 40, y: 0, width: 720, height: 600)))
    }

    #if compiler(>=6.4)
    @available(iOS 27.1, *)
    @Test func photoAndGalleryRespectActiveDisplayDivision() async throws {
        let page = LiquidGlassAlbumController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        page.view.layoutIfNeeded()
        let safe = page.view.safeAreaLayoutGuide.layoutFrame
        let cuts = page.view.reservedRegions(kind: .division).map { safe.intersection($0.frame) }.filter { !$0.isEmpty }
        guard let cut = cuts.first else { return }
        let settled = await waitForCondition {
            page.view.layoutIfNeeded()
            guard let photo = page.view.allSubviews(of: UIImageView.self).first(where: { $0.accessibilityIdentifier == "glassAlbum.preview" }),
                  let grid = page.view.allSubviews(of: QuickLayoutScrollView.self).first(where: { $0.accessibilityIdentifier == "glassAlbum.gallery" })
            else { return false }
            let image = photo.convert(photo.bounds, to: page.view)
            let gallery = grid.convert(grid.bounds, to: page.view)
            guard !image.isEmpty, !gallery.isEmpty, safe.contains(image), safe.contains(gallery),
                  !image.intersects(cut), !gallery.intersects(cut) else { return false }
            return cut.height > cut.width ? (image.midX < cut.midX) != (gallery.midX < cut.midX)
                : (image.midY < cut.midY) != (gallery.midY < cut.midY)
        }
        print("Album active division \(cut), safe \(safe)")
        #expect(settled)
    }
    #endif

    @available(iOS 26.0, *)
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraLarge])
    func reflowsExistingPageWhenDetailContainerResizes(category: UIContentSizeCategory) async throws {
        let host = UIViewController()
        let page = LiquidGlassAlbumController()
        let window = try makeVisibleTestWindow(rootViewController: host, contentSizeCategory: category)
        defer { window.isHidden = true }
        host.addChild(page)
        host.view.addSubview(page.view)
        page.didMove(toParent: host)
        // 放在容器坐标中间，显式移动、缩放同一控制器，避开测试设备自身的屏幕边缘。
        for size in [CGSize(width: 350, height: 620), CGSize(width: 570, height: 300), CGSize(width: 750, height: 310),
                     CGSize(width: 1100, height: 720), CGSize(width: 530, height: 750),
                     CGSize(width: 350, height: 620)] {
            window.frame.size = CGSize(width: size.width + 80, height: size.height + 140)
            host.view.frame = window.bounds
            page.view.frame = CGRect(origin: CGPoint(x: 40, y: 70), size: size)
            page.view.setNeedsLayout()
            var frames = ""
            let success = await waitForCondition {
                page.view.layoutIfNeeded()
                let safe = page.view.safeAreaLayoutGuide.layoutFrame
                guard let image = page.view.allSubviews(of: UIImageView.self).first(where: { $0.accessibilityIdentifier == "glassAlbum.preview" }),
                      let favorite = page.view.allSubviews(of: UIButton.self).first(where: { $0.accessibilityIdentifier == "glassAlbum.favorite" }),
                      let first = page.view.allSubviews(of: UIButton.self).first(where: { $0.accessibilityIdentifier == "glassAlbum.photo.ridge" })
                else {
                    frames = page.view.allSubviews(of: UIView.self).compactMap(\.accessibilityIdentifier)
                        .filter { $0.hasPrefix("glassAlbum.") }.joined(separator: ",")
                    return false
                }
                let picture = image.convert(image.bounds, to: page.view)
                let control = favorite.convert(favorite.bounds, to: page.view)
                let tile = first.convert(first.bounds, to: page.view)
                frames = "photo \(picture), favorite \(control), tile \(tile)"
                guard safe.contains(picture), picture.contains(control), control.width >= 44, tile.width >= 44 else { return false }
                let wide = safe.width >= (category.isAccessibilityCategory ? 900 : (safe.height < 400 ? 520 : 620)) && safe.width > safe.height
                return wide ? tile.minX >= picture.maxX : tile.minY >= picture.maxY
            }
            #expect(success, "Page size \(size), category \(category), safe \(page.view.safeAreaLayoutGuide.layoutFrame), \(frames)")
        }
    }
}
