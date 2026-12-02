import ImageIO
import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@available(iOS 26.0, *)
final class ChatBackgroundController: ChatSettingsTableController, PHPickerViewControllerDelegate {
    private let directory: ConversationDirectory
    private let contact: ChatContact
    private let presets: [ChatWallpaper] = [.system, .mist, .sage, .rose]
    private var selection: ChatWallpaper
    private var photo: UIImage?
    private var pendingPhoto: Data?
    private var importProgress: Progress?
    private var generation = UUID()

    init(entry: ConversationEntry, directory: ConversationDirectory) {
        self.directory = directory
        contact = entry.contact
        selection = entry.preferences.wallpaper
        photo = directory.preferencesStore.photoURL(selection).flatMap { UIImage(contentsOfFile: $0.path) }
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func localize() {
        title = Localization.text("chats.settings.background")
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: Localization.text("chats.background.apply"),
                                                            style: .done, target: self, action: #selector(apply))
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "chats.background.apply"
        render()
    }

    private func render() {
        navigationItem.rightBarButtonItem?.isEnabled = importProgress == nil && selection != directory.entries[contact]?.preferences.wallpaper
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 4 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 2 ? presets.count : 1 }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 { return previewCell() }
        if path.section == 1 {
            let cell = UITableViewCell()
            cell.selectionStyle = .none
            cell.contentConfiguration = UIHostingConfiguration {
                ChatArtworkGallery(selection: selection) { [weak self] art in self?.select(.artwork(art)) }
                    .environment(\.layoutDirection, Localization.currentLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight)
            }.margins(.all, 12)
            return cell
        }
        if path.section == 3 {
            let cell = row(Localization.text("chats.background.choosePhoto"))
            cell.accessibilityIdentifier = "chats.background.choosePhoto"
            if importProgress != nil {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
            } else if case .photo = selection {
                cell.accessoryType = .checkmark
                cell.accessibilityTraits.insert(.selected)
            }
            return cell
        }
        let wallpaper = presets[path.row]
        let cell = row(wallpaper.title)
        cell.accessibilityIdentifier = "chats.background.preset.\(path.row)"
        if selection == wallpaper {
            cell.accessoryType = .checkmark
            cell.accessibilityTraits.insert(.selected)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 1: Localization.text("chats.background.gallery")
        case 2: Localization.text("chats.background.colors")
        default: nil
        }
    }

    private func row(_ title: String) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = cell.defaultContentConfiguration()
        content.text = title
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        return cell
    }

    private func previewCell() -> UITableViewCell {
        let cell = ChatWallpaperPreviewCell(style: .default, reuseIdentifier: nil)
        cell.configure(selection, photo: photo)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 2 {
            select(presets[path.row])
        } else if path.section == 3 {
            cancelImport()
            render()
            var config = PHPickerConfiguration()
            config.filter = .images
            config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            present(picker, animated: true)
        }
    }

    private func select(_ wallpaper: ChatWallpaper) {
        cancelImport()
        selection = wallpaper
        render()
        revealPreview()
    }

    private func revealPreview() {
        let preview = IndexPath(row: 0, section: 0)
        if tableView.indexPathsForVisibleRows?.contains(preview) != true {
            tableView.scrollToRow(at: preview, at: .top, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            if let provider = results.first?.itemProvider { self?.importPhoto(from: provider) }
        }
    }

    func importPhoto(from provider: NSItemProvider) {
        let token = generation
        importProgress = provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
            // The provider owns the URL only for this callback. Decode to a bounded JPEG here.
            let data = url.flatMap(Self.photoData)
            Task { @MainActor [weak self] in
                guard let self, generation == token else { return }
                importProgress = nil
                if let data, let image = UIImage(data: data) {
                    pendingPhoto = data
                    photo = image
                    selection = .photo(UUID())
                } else {
                    presentPhotoError()
                }
                render()
                if data != nil { revealPreview() }
            }
        }
        render()
    }

    nonisolated static func photoData(at url: URL) -> Data? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2048]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
    }

    private func cancelImport() {
        generation = UUID()
        importProgress?.cancel()
        importProgress = nil
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if navigationController == nil || isMovingFromParent { cancelImport() }
    }

    @objc private func apply() {
        guard directory.entries[contact] != nil, importProgress == nil else { return }
        do {
            var wallpaper = selection
            if case .photo = selection, let pendingPhoto { wallpaper = try directory.preferencesStore.storePhoto(pendingPhoto) }
            directory.update(contact) { $0.preferences.wallpaper = wallpaper }
            navigationController?.popViewController(animated: true)
        } catch {
            presentPhotoError()
        }
    }

    private func presentPhotoError() {
        let alert = UIAlertController(title: Localization.text("imessage.error.title"),
                                      message: Localization.text("chats.background.error"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localization.text("imessage.action.ok"), style: .default))
        present(alert, animated: true)
    }
}
