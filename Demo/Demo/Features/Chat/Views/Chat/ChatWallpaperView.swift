import ChatCore
import QuickLayout
import QuickLayoutKit
import UIKit

/// The photo is softened against the dynamic system background so translucent bubbles stay legible.
final class ChatWallpaperView: UIView {
    private let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        clipsToBounds = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.frame = bounds
        imageView.contentMode = .scaleAspectFill
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func apply(_ wallpaper: ChatWallpaper, photo: UIImage?) {
        imageView.backgroundColor = wallpaper.color
        switch wallpaper {
        case .artwork(let art): imageView.image = art.image()
        case .photo: imageView.image = photo
        default: imageView.image = nil
        }
        imageView.alpha = imageView.image == nil ? 1 : 0.48
    }
}

@available(iOS 26.0, *)
final class ChatWallpaperPreviewCell: QuickLayoutTableViewCell {
    private let incoming = TextBubbleView()
    private let outgoing = TextBubbleView()

    override var body: Layout {
        VStack(spacing: 12) {
            incoming.padding(.trailing, 30).frame(maxWidth: .infinity, alignment: .leading)
            outgoing.padding(.leading, 30).frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(.horizontal, 16).padding(.vertical, 24)
    }

    func configure(_ wallpaper: ChatWallpaper, photo: UIImage?) {
        selectionStyle = .none
        isAccessibilityElement = true
        accessibilityLabel = ChatPresentation.strings.text("chats.background.preview")
        accessibilityValue = wallpaper.title
        contentView.isUserInteractionEnabled = false
        let background = ChatWallpaperView()
        background.apply(wallpaper, photo: photo)
        backgroundView = background
        incoming.configure(.init(id: 0, direction: .incoming, text: ChatPresentation.strings.text("chats.meet"), deliveryText: nil))
        outgoing.configure(.init(id: 1, direction: .outgoing, text: ChatPresentation.strings.text("chats.arrived"), deliveryText: nil))
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }
}
