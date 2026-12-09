public struct VideoEpisode: Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

@MainActor
public protocol VideoEpisodeSource: AnyObject {
    func episodes() -> [VideoEpisode]
    func resolve(_ episode: VideoEpisode) async throws -> VideoItem
}
