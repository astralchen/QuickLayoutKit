import Foundation

/// 大厅目录描述开房时的资料与玩法，房内变更由对应会话持有。
struct RoomListing: Identifiable, Equatable {
    enum Cover: String {
        case record, radio, duet, jazz, city, arcade, book, cafe, guitar, travel, cinema, study
    }

    let information: RoomInformation
    let initialMode: RoomMode
    let audienceCount: Int
    let cover: Cover
    var id: String { information.roomID }
    var coverAssetName: String { "RoomCover" + cover.rawValue.capitalized }

    static let catalog: [Self] = [
        .init(information: .init(roomID: "9527", hostDisplayName: "星河"),
              initialMode: .party, audienceCount: 1_280, cover: .record),
        room("radio", id: "1038", mode: .individual, audience: 286, cover: .radio),
        room("duet", id: "2066", mode: .pk(styleID: "room.nine"), audience: 642, cover: .duet),
        room("jazz", id: "1107", mode: .individual, audience: 194, cover: .jazz),
        room("city", id: "2710", mode: .party, audience: 358, cover: .city),
        room("arcade", id: "3308", mode: .party, audience: 516, cover: .arcade),
        room("book", id: "4126", mode: .individual, audience: 76, cover: .book),
        room("cafe", id: "5320", mode: .party, audience: 249, cover: .cafe),
        room("guitar", id: "6105", mode: .individual, audience: 403, cover: .guitar),
        room("travel", id: "7421", mode: .party, audience: 167, cover: .travel),
        room("cinema", id: "8014", mode: .party, audience: 328, cover: .cinema),
        room("study", id: "9056", mode: .individual, audience: 118, cover: .study),
        room("story", id: "1195", mode: .individual, audience: 89, cover: .book),
        room("encore", id: "2248", mode: .pk(styleID: "room.nine"), audience: 735, cover: .duet),
        room("letters", id: "3581", mode: .individual, audience: 152, cover: .radio),
        room("indie", id: "4673", mode: .party, audience: 207, cover: .guitar),
    ]

    private static func room(_ topic: String, id: String, mode: RoomMode, audience: Int, cover: Cover) -> Self {
        let info = RoomInformation(titleKey: "liveRoom.lobby.\(topic).title", subtitleKey: "liveRoom.lobby.\(topic).subtitle",
                                   roomID: id, hostDisplayName: "星河")
        return .init(information: info, initialMode: mode, audienceCount: audience, cover: cover)
    }
}
