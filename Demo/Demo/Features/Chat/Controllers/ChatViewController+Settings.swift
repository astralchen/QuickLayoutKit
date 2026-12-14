import UIKit

@available(iOS 26.0, *)
extension ChatViewController {
    func showSettings() {
        guard let directory, let navigationController, navigationController.topViewController === self else { return }
        view.endEditing(true)
        let page = ChatSettingsController(chat: self, directory: directory)
        settingsPage = page
        navigationController.pushViewController(page, animated: true)
    }

    func refreshSettings() {
        guard let directory, let entry = directory.entries[contact] else { return }
        if viewModel.alias != entry.preferences.alias {
            viewModel.alias = entry.preferences.alias
            if isViewLoaded { reloadLocalizedContent() }
        }
        if isViewLoaded, appliedWallpaper != entry.preferences.wallpaper {
            let wallpaper = entry.preferences.wallpaper
            let photo = directory.preferencesStore.photoURL(wallpaper).flatMap { UIImage(contentsOfFile: $0.path) }
            conversationView.setWallpaper(wallpaper, photo: photo)
            appliedWallpaper = wallpaper
        }
        settingsPage?.refresh()
    }

    var canClearHistory: Bool {
        !viewModel.messages.isEmpty || (viewModel.historySource != nil && !viewModel.historyInvalidated
            && viewModel.historyState != .exhausted)
    }

    func clearChatHistory() {
        guard canClearHistory else { return }
        audioController.stopPlayback()
        audioTranscription.cancelPending()
        hasNewMessages = false
        if let databaseTimeline {
            performDatabaseAction { try await databaseTimeline.delete(nil) }
            return
        }
        (attachmentStore as? PageAttachmentStore)?.clearMessageFiles(viewModel.messages)
        viewModel.clearHistory()
        conversationView.initialPresentation.finishWaitingForHistory()
        directory?.update(contact) {
            $0.preferences.historyCleared = true
            $0.unread = 0
            $0.seed.removeAll()
            $0.loadsAlexHistory = false
            $0.lastMessage = nil
        }
    }
}
