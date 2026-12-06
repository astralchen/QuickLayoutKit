import QuickLayout
import QuickLayoutKit
import UIKit

/// 显示房间封面和标题的浮窗内容视图。
final class RoomFloatingWindowContentView: QuickLayoutView {
    private let cover: UIImageView
    private let shade = QuickLayoutLinearGradientView(colors: [.clear, .black.withAlphaComponent(0.85)])
    private let name = UILabel()

    init(room: RoomListing, title: String) {
        cover = UIImageView(image: UIImage(named: room.coverAssetName))
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        name.font = .preferredFont(forTextStyle: .caption1)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 2
        name.textColor = .white
        name.text = title
    }

    required init?(coder: NSCoder) { nil }

    override var body: Layout {
        cover.resizable()
            .aspectRatio(3.0 / 4, contentMode: .fit)
            .constrainedSize(maxWidth: 108)
            .overlay {
                GeometryReader { [shade, name] card in
                    shade.resizable()
                        .overlay(alignment: .bottom) {
                            name.resizable(axis: .horizontal)
                                .padding([.horizontal, .bottom], 8)
                        }
                        .padding(.top, card.size.height / 2)
                }
            }
    }
}
