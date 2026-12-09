import UIKit
import AVFoundation

@MainActor
private final class ControlFactory: PlayerControlFactory {
    weak var controller: VideoPlayerViewController?
    init(_ controller: VideoPlayerViewController) { self.controller = controller }
    func makeDefaultView(for part: PlayerControlPart) -> UIView {
        controller?.surface.defaultView(part) ?? UIView()
    }
    func bind(_ button: UIButton, to action: PlayerControlAction) { controller?.bind(button, action: action) }
}

@MainActor
final class PlayerMenuBinding {
    let originalMenu: UIMenu?
    let wasPrimary: Bool

    init(button: UIButton) {
        originalMenu = button.menu
        wasPrimary = button.showsMenuAsPrimaryAction
    }
}

extension VideoPlayerViewController {
    func installControlsIfReady() {
        guard displayMode == .fullscreen || displayMode == .inline, !scrubbing, !changingOrientation, trackingControls.allObjects.isEmpty else { return }
        let placement: PlayerControlsPlacement = displayMode == .fullscreen ? .fullscreen : .inline
        guard controlsDirty || installedPlacement != placement else { return }
        let focused = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? UIView
        let identifier = focused?.accessibilityIdentifier
        controlsDirty = false
        installedPlacement = placement
        for input in customInputs.allObjects {
            input.removeTarget(self, action: #selector(beginCustomTracking(_:)), for: [.touchDown, .editingDidBegin])
            input.removeTarget(self, action: #selector(endCustomTracking(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .editingDidEnd])
        }
        customInputs.removeAllObjects()
        unbindControls()
        surface.resetControlViews()
        let factory = ControlFactory(self)
        if let overlay = controlsConfiguration.makeView?(.overlay, placement, factory) {
            surface.installOverlay(overlay)
            observeTracking(in: overlay)
        } else {
            for part in VideoPlaybackSurface.parts {
                if let view = controlsConfiguration.makeView?(.part(part), placement, factory) {
                    surface.install(view, for: part)
                    observeTracking(in: view)
                }
            }
        }
        surface.updateCustomControls(using: self)
        if let identifier, focused?.window == nil {
            let replacement = boundControls.first { $0.accessibilityIdentifier == identifier }
            UIAccessibility.post(notification: .layoutChanged, argument: replacement ?? surface.expand)
        }
        surface.setNeedsLayout()
    }

    private func observeTracking(in view: UIView) {
        if let button = view as? UIButton, customMenuBindings.object(forKey: button) != nil { return }
        if let input = view as? UIControl, input !== surface.slider {
            customInputs.add(input)
            input.addTarget(self, action: #selector(beginCustomTracking(_:)), for: [.touchDown, .editingDidBegin])
            input.addTarget(self, action: #selector(endCustomTracking(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .editingDidEnd])
        }
        for child in view.subviews { observeTracking(in: child) }
    }

    @objc private func beginCustomTracking(_ input: UIControl) {
        trackingControls.add(input)
        setVisible(true)
    }

    @objc private func endCustomTracking(_ input: UIControl) {
        trackingControls.remove(input)
        // Finish delivering this event to the old control before replacing its subtree.
        Task { @MainActor [weak self] in self?.installControlsIfReady(); self?.scheduleHide() }
    }

    func skip(seconds: Double) {
        session.seek(to: CMTime(seconds: session.state.progress.position.seconds + seconds, preferredTimescale: 600))
    }

    func configureMenuButtons() {
        for button in [surface.speed, surface.more] {
            button.menuVisibilityChanged = { [weak self, weak button] visible in
                guard let self, let button else { return }
                if visible {
                    activeMenuButton = button
                    setVisible(true)
                } else if activeMenuButton === button {
                    activeMenuButton = nil
                    scheduleHide()
                }
            }
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button, button.menu == nil else { return }
                showPanel(from: button, menu: button === surface.speed ? speedMenu() : moreMenu(from: button))
            }, for: .touchUpInside)
        }
        updateMenuPresentation(usesSystemMenu: true)
    }

    private func installPlayerMenu(on button: UIButton) {
        let items = UIDeferredMenuElement.uncached { [weak self, weak button] complete in
            guard let self, let button else { complete([]); return }
            let menu = button === surface.speed ? speedMenu() : moreMenu(from: button)
            complete(menu.children)
        }
        button.menu = UIMenu(children: [items])
        button.showsMenuAsPrimaryAction = true
    }

    func updateMenuPresentation(usesSystemMenu: Bool) {
        guard (surface.speed.menu != nil) != usesSystemMenu else { return }
        let custom = customMenuBindings.keyEnumerator().allObjects.compactMap { $0 as? UIButton }
        let buttons: [UIButton] = [surface.speed, surface.more]
        for button in buttons + custom {
            if usesSystemMenu {
                installPlayerMenu(on: button)
            } else {
                button.contextMenuInteraction?.dismissMenu()
                button.menu = nil
                button.showsMenuAsPrimaryAction = false
            }
        }
    }

    var visibleCustomMenu: UIButton? {
        boundControls.first { button in
            guard customMenuBindings.object(forKey: button) != nil, let interaction = button.contextMenuInteraction else { return false }
            return interaction.menuAppearance != .unknown
        }
    }

    func dismissPlayerMenus() {
        (activeMenuButton ?? visibleCustomMenu)?.contextMenuInteraction?.dismissMenu()
        closePanel()
    }

    func userBack() {
        if activeMenuButton != nil || visibleCustomMenu != nil || panel != nil { dismissPlayerMenus(); return }
        if displayMode == .fullscreen { Task { try? await exitFullscreen() } }
    }

    func closePanel() {
        guard let panel else { return }
        cancelManualEpisode()
        panel.removeFromSuperview()
        self.panel = nil
        UIAccessibility.post(notification: .layoutChanged, argument: panelTrigger)
        panelTrigger = nil
        scheduleHide()
    }

    private func showPanel(from trigger: UIButton, menu: UIMenu) {
        panelTrigger = trigger
        replacePanel(menu.children)
    }

    func speedMenu() -> UIMenu {
        let actions = Self.speeds.map { rate in
            UIAction(title: surface.localization.speedTitle(rate), state: session.preferredRate == rate ? .on : .off) { [weak self] _ in
                self?.session.preferredRate = rate
                self?.closePanel()
            }
        }
        return UIMenu(title: surface.localization.text("Playback speed"), children: actions)
    }

    func moreMenu(from trigger: UIButton) -> UIMenu {
        let title = surface.localization.text
        var items: [UIMenuElement] = [
            UIAction(title: title("Back 10 seconds"), image: UIImage(systemName: "gobackward.10")) { [weak self] _ in
                self?.skip(seconds: -10)
                self?.closePanel()
            },
            UIAction(title: title("Forward 10 seconds"), image: UIImage(systemName: "goforward.10")) { [weak self] _ in
                self?.skip(seconds: 10)
                self?.closePanel()
            }
        ]
        if displayMode == .fullscreen && effectiveFullscreenOrientationPolicy == .automatic {
            for direction in [PlayerFullscreenOrientation.portrait, .landscape] {
                let name = title(direction == .portrait ? "Portrait" : "Landscape")
                items.append(UIAction(title: name, state: targetFullscreenOrientation == direction ? .on : .off) { [weak self] _ in
                    self?.closePanel()
                    Task { try? await self?.setFullscreenOrientation(direction) }
                })
            }
        }
        items.append(speedMenu())
        if let entries = episodeSource?.episodes(), entries.count > 1 {
            items.append(UIAction(title: title("Episodes")) { [weak self, weak trigger] _ in
                guard let self else { return }
                panelTrigger = trigger
                let episodes = entries.map { entry in
                    UIAction(title: entry.title, state: entry.id == session.state.item?.id ? .on : .off) { [weak self] _ in
                        self?.resolve(entry, automatically: false)
                    }
                }
                replacePanel(episodes)
            })
        }
        return UIMenu(children: items)
    }

    private func replacePanel(_ items: [UIMenuElement]) {
        let selectedIndex = items.firstIndex { ($0 as? UIAction)?.state == .on }
        panel?.removeFromSuperview()
        let scroll = UIScrollView()
        scroll.backgroundColor = UIColor(white: 0.12, alpha: 1)
        scroll.layer.cornerRadius = 12
        scroll.accessibilityViewIsModal = true
        scroll.accessibilityIdentifier = "playback.options"
        let stack = UIStackView()
        stack.axis = .vertical
        let close = UIAction(title: surface.localization.text("Close")) { [weak self] _ in self?.closePanel() }
        for (index, item) in (items + [close]).enumerated() {
            let button = UIButton(type: .system)
            if selectedIndex != nil {
                var configuration = UIButton.Configuration.plain()
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 32)
                button.configuration = configuration
            }
            if index == selectedIndex {
                let mark = UIImageView(image: UIImage(systemName: "checkmark"))
                mark.isAccessibilityElement = false
                mark.translatesAutoresizingMaskIntoConstraints = false
                button.addSubview(mark)
                NSLayoutConstraint.activate([
                    mark.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -8),
                    mark.centerYAnchor.constraint(equalTo: button.centerYAnchor)
                ])
                button.isSelected = true
                button.accessibilityTraits.insert(.selected)
            }
            button.setTitle(item.title, for: .normal)
            button.titleLabel?.font = .preferredFont(forTextStyle: .body)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.titleLabel?.numberOfLines = 0
            button.tintColor = .white
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            if let action = item as? UIAction {
                button.addAction(action, for: .touchUpInside)
            } else if let submenu = item as? UIMenu {
                button.addAction(UIAction { [weak self] _ in self?.replacePanel(submenu.children) }, for: .touchUpInside)
            }
            stack.addArrangedSubview(button)
        }
        surface.addSubview(scroll)
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor)
        ])
        panel = scroll
        surface.setNeedsLayout()
        surface.layoutIfNeeded()
        setVisible(true)
        if let selectedIndex {
            let selected = stack.arrangedSubviews[selectedIndex]
            scroll.scrollRectToVisible(selected.convert(selected.bounds, to: scroll), animated: false)
        }
        UIAccessibility.post(notification: .layoutChanged, argument: selectedIndex.map { stack.arrangedSubviews[$0] } ?? stack.arrangedSubviews.first)
    }

    private func cancelManualEpisode() { if !automaticEpisode { cancelEpisode() } }
    func cancelAutomaticEpisode() { if automaticEpisode { cancelEpisode() } }
    func cancelEpisode() {
        episodeResolution?.cancel()
        episodeResolution = nil
        pendingNext = nil
        automaticEpisode = false
    }

    func startNextEpisode() {
        guard automaticallyPlaysNextEpisode, let source = episodeSource,
              let id = session.state.item?.id else { return }
        let entries = source.episodes()
        guard let current = entries.firstIndex(where: { $0.id == id }), entries.indices.contains(current + 1) else { return }
        resolve(entries[current + 1], automatically: true)
    }

    private func resolve(_ episode: VideoEpisode, automatically: Bool) {
        cancelEpisode()
        guard let source = episodeSource else { return }
        automaticEpisode = automatically
        let original = session.player.currentItem
        episodeResolution = Task { [weak self] in
            do {
                let item = try await source.resolve(episode)
                try Task.checkCancellation()
                guard let self, item.id == episode.id, session.player.currentItem === original else { return }
                let commit = { [weak self] in
                    guard let self, session.player.currentItem === original else { return }
                    if automatically && (!automaticallyPlaysNextEpisode || session.state.intent != .play) { return }
                    cancelEpisode()
                    closePanel()
                    session.load(item, autoplay: true)
                }
                if automatically && pictureInPictureState == .stopping { pendingNext = commit } else { commit() }
            } catch {
                guard let self, !Task.isCancelled, session.player.currentItem === original else { return }
                if !automatically {
                    replacePanel([UIAction(title: surface.localization.text("Retry") + " · " + episode.title) { [weak self] _ in
                        self?.resolve(episode, automatically: false)
                    }])
                }
            }
        }
    }

    func removeControlBinding(from button: UIButton) {
        button.removeAction(identifiedBy: UIAction.Identifier("QuickLayoutKit.Player.control"), for: .touchUpInside)
        if let binding = customMenuBindings.object(forKey: button) {
            button.contextMenuInteraction?.dismissMenu()
            button.menu = binding.originalMenu
            button.showsMenuAsPrimaryAction = binding.wasPrimary
            customMenuBindings.removeObject(forKey: button)
        }
    }

    func bind(_ button: UIButton, action: PlayerControlAction) {
        removeControlBinding(from: button)
        registerBinding(button)
        if action == .showMore {
            customMenuBindings.setObject(PlayerMenuBinding(button: button), forKey: button)
            if surface.speed.menu != nil {
                installPlayerMenu(on: button)
            } else {
                button.menu = nil
                button.showsMenuAsPrimaryAction = false
            }
        }
        button.addAction(UIAction(identifier: UIAction.Identifier("QuickLayoutKit.Player.control")) { [weak self, weak button] _ in
            guard let self, let button else { return }
            switch action {
            case .showMore:
                guard button.menu == nil, panel == nil else { return }
                showPanel(from: button, menu: moreMenu(from: button))
            case .userBack: userBack()
            }
        }, for: .touchUpInside)
    }
}
