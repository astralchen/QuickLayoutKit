//
//  ContentConfigurationListViewModel.swift
//  Demo
//
//  Created by Codex on 2026/8/15.
//

import Foundation

@MainActor
final class ContentConfigurationListViewModel {

    struct Configuration: Equatable {
        let repetitionCount: Int
        let headerTitleKey: String?
        let headerDetailKey: String?
        let footerTitleKey: String?

        init(
            repetitionCount: Int,
            headerTitleKey: String? = nil,
            headerDetailKey: String? = nil,
            footerTitleKey: String? = nil
        ) {
            self.repetitionCount = repetitionCount
            self.headerTitleKey = headerTitleKey
            self.headerDetailKey = headerDetailKey
            self.footerTitleKey = footerTitleKey
        }

        static let collection = Configuration(
            repetitionCount: 3,
            headerTitleKey: "demo.contentConfiguration.collection.header",
            headerDetailKey: "demo.contentConfiguration.collection.header.detail",
            footerTitleKey: "demo.contentConfiguration.collection.footer"
        )

        static let table = Configuration(
            repetitionCount: 3,
            headerTitleKey: "demo.contentConfiguration.table.header",
            headerDetailKey: "demo.contentConfiguration.table.header.detail",
            footerTitleKey: "demo.contentConfiguration.table.footer"
        )
    }

    struct State {
        var expandedIDs: Set<ContentConfigurationListItemID> = []
        let items: [ContentConfigurationListItem]
        let headerTitle: String?
        let headerDetail: String?
        let footerTitle: String?
    }

    private let configuration: Configuration
    private let localizer: Localizer
    private var render: ((State) -> Void)?

    private(set) var state: State

    init(
        configuration: Configuration,
        localizer: Localizer
    ) {
        self.configuration = configuration
        self.localizer = localizer
        state = Self.makeState(
            configuration: configuration,
            localizer: localizer
        )
    }

    convenience init(configuration: Configuration) {
        self.init(configuration: configuration, localizer: .live)
    }

    convenience init(localizer: Localizer) {
        self.init(configuration: .collection, localizer: localizer)
    }

    convenience init() {
        self.init(configuration: .collection, localizer: .live)
    }

    func bind(_ render: @escaping (State) -> Void) {
        self.render = render
        render(state)
    }

    func toggleExpansion(for id: ContentConfigurationListItemID) {
        if !state.expandedIDs.insert(id).inserted {
            state.expandedIDs.remove(id)
        }
        render?(state)
    }

    func refreshLocalizedContent() {
        let expandedIDs = state.expandedIDs
        state = Self.makeState(
            configuration: configuration,
            localizer: localizer
        )
        state.expandedIDs = expandedIDs
        render?(state)
    }

    private static func makeState(
        configuration: Configuration,
        localizer: Localizer
    ) -> State {
        State(
            items: ContentConfigurationListFactory.localizedItems(
                repeating: configuration.repetitionCount,
                localizer: localizer
            ),
            headerTitle: localizedText(
                for: configuration.headerTitleKey,
                localizer: localizer
            ),
            headerDetail: localizedText(
                for: configuration.headerDetailKey,
                localizer: localizer
            ),
            footerTitle: localizedText(
                for: configuration.footerTitleKey,
                localizer: localizer
            )
        )
    }

    private static func localizedText(
        for key: String?,
        localizer: Localizer
    ) -> String? {
        guard let key else { return nil }
        return localizer.text(key)
    }
}
