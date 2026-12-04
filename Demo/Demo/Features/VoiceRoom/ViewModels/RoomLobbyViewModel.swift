import Foundation

@MainActor
final class RoomLobbyViewModel {
    enum Feed: String, CaseIterable { case discover, following }

    struct State: Equatable {
        var feed: Feed
        var featuredRooms: [RoomListing] = []
        var rooms: [RoomListing]
    }

    private let catalog: [RoomListing]
    private var sessions: [String: VoiceRoomViewModel] = [:]

    init(catalog: [RoomListing] = RoomListing.catalog) {
        self.catalog = catalog
    }

    func state(for feed: Feed) -> State {
        switch feed {
        case .discover:
            return State(feed: feed, featuredRooms: Array(catalog.prefix(6)), rooms: Array(catalog.dropFirst()))
        case .following:
            let rooms = catalog.filter { sessions[$0.id]?.state.isFollowing == true }
            return State(feed: feed, rooms: rooms)
        }
    }

    func session(for room: RoomListing) -> VoiceRoomViewModel {
        if let session = sessions[room.id] { return session }
        let snapshot = VoiceRoomViewModel.makeDefaultStageSnapshot(roomMode: room.initialMode)
        let messages: [RoomPublicMessage]
        if room.cover == .record {
            messages = RoomPublicChatFixtures.messages
        } else {
            let host = VoiceRoomViewModel.hostAssignment.occupant!
            let author = RoomPublicMessage.Author(id: host.userID, name: .localized(host.nameKey), role: .host)
            messages = [
                .init(id: "welcome", content: .system(.localized("liveRoom.publicChat.welcome"))),
                .init(id: "topic", content: .text(author: author, body: .localized(room.information.subtitleKey)))
            ]
        }
        let session = VoiceRoomViewModel(publicMessages: messages, stageSnapshot: snapshot,
                                         audienceCount: room.audienceCount, roomInformation: room.information)
        sessions[room.id] = session
        return session
    }
}
