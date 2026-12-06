import UIKit

/// 显示房间封面和标题的浮窗内容视图。
final class RoomFloatingWindowContentView: UIView {
    private let cover: UIImageView
    private let shade = CAGradientLayer()
    private let name = UILabel()

    init(room: RoomListing, title: String) {
        cover = UIImageView(image: UIImage(named: room.coverAssetName))
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        addSubview(cover)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.85).cgColor]
        layer.addSublayer(shade)
        name.font = .preferredFont(forTextStyle: .caption1)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 2
        name.textColor = .white
        name.text = title
        addSubview(name)
    }

    required init?(coder: NSCoder) { nil }

    /// 返回适合给定空间的 3:4 封面尺寸，最大宽度为 108 点。
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = min(108, size.width, size.height * 3 / 4)
        return CGSize(width: width, height: width * 4 / 3)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cover.frame = bounds
        shade.frame = CGRect(x: 0, y: bounds.midY, width: bounds.width, height: bounds.height / 2)
        let width = max(0, bounds.width - 16)
        let height = min(name.sizeThatFits(CGSize(width: width, height: bounds.height)).height, bounds.height / 2)
        name.frame = CGRect(x: 8, y: bounds.maxY - 8 - height, width: width, height: height)
    }
}
