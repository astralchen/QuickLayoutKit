import Foundation

@MainActor
final class BoardingPassViewModel {
    struct State: Equatable {
        var spacious = false
        var spacing: Int { spacious ? 28 : 12 }
        var isDashed = true
        var showsUpdatedPass = false
        var gate: String { showsUpdatedPass ? "B07" : "A12" }
        var isExpanded = false
        var showsSettings = false
    }

    private(set) var state = State() {
        didSet {
            if state != oldValue { observer?(state) }
        }
    }
    private var observer: ((State) -> Void)?

    func bind(_ observer: @escaping (State) -> Void) {
        self.observer = observer
        observer(state)
    }

    func setSpacious(_ value: Bool) { state.spacious = value }
    func setDashed(_ value: Bool) { state.isDashed = value }
    func changeGate() { state.showsUpdatedPass.toggle() }
    func openBaggage() { state.isExpanded = false }
    func toggleBaggage() { state.isExpanded.toggle() }
    func toggleSettings() { state.showsSettings.toggle() }
}
