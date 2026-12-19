import QuickLayoutKit
import UIKit

/// 全页由控制器展示，局部空状态只占用所在列表或内容区。
@MainActor
struct EmptyState {
    let text: String
    var secondaryText: String?
    var symbol: String?
    var isSearch = false

    @available(iOS 17.0, *)
    var configuration: UIContentUnavailableConfiguration {
        var content = isSearch ? UIContentUnavailableConfiguration.search() : .empty()
        content.text = text
        content.secondaryText = secondaryText
        if let symbol { content.image = UIImage(systemName: symbol) }
        return content
    }

    func makeView() -> UIView {
        if #available(iOS 17.0, *) {
            return UIContentUnavailableView(configuration: configuration)
        }
        return makeFallbackView()
    }

    func makeFallbackView() -> UIView {
        let imageName = isSearch ? "magnifyingglass" : symbol
        let icon = UIImageView(image: imageName.flatMap { UIImage(systemName: $0) })
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit
        let title = JournalLabel(.title3)
        title.textAlignment = .center
        title.text = text
        let detail = JournalLabel(.body, color: .secondaryLabel)
        detail.textAlignment = .center
        detail.text = secondaryText
        return QuickLayoutView {
            VStack(spacing: 10) {
                if icon.image != nil { icon.resizable().frame(width: 40, height: 40) }
                title.resizable(axis: .horizontal)
                if detail.text != nil { detail.resizable(axis: .horizontal) }
            }
            .frame(maxWidth: 540)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}
