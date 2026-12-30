import ChatCore
import SwiftUI
import UIKit

@available(iOS 26.0, *)
struct ChatArtworkGallery: View {
    let selection: ChatWallpaper
    let choose: (ChatArtwork) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    // Thumbnails are shared across cells. The timeline loads only the selected full image.
    private static let thumbnails: [ChatArtwork: UIImage] = Dictionary(uniqueKeysWithValues: ChatArtwork.allCases.compactMap { art in
        guard let image = art.image(thumbnail: true) else { return nil }
        return (art, image)
    })

    var body: some View {
        let minimum: CGFloat = typeSize.isAccessibilitySize ? 146 : 94
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 10)], alignment: .leading, spacing: 12) {
            ForEach(ChatArtwork.allCases, id: \.self) { art in
                let selected = selection == .artwork(art)
                Button { choose(art) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Color(uiColor: .secondarySystemFill)
                            .aspectRatio(verticalSize == .compact ? 1.9 : 1.35, contentMode: .fit)
                            .overlay {
                                if let image = Self.thumbnails[art] {
                                    Image(uiImage: image).resizable().scaledToFill()
                                }
                            }
                            .clipShape(.rect(cornerRadius: 10))
                            .overlay {
                                if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 3) }
                            }
                            .overlay(alignment: .bottomTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill").font(.body.bold())
                                        .symbolRenderingMode(.palette).foregroundStyle(.white, Color.accentColor)
                                        .padding(5)
                                }
                            }
                        Text(art.title).font(.caption).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(art.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("chats.artwork." + art.rawValue)
            }
        }
    }
}
