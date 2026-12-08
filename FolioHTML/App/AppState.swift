import Foundation
import Observation
import SwiftUI
import HTMLReaderCore

/// Main observable state coordinating the document library, active reader navigation, and preferences.
@MainActor
@Observable
final class AppState {
    private let store: LibraryStore

    var documents: [DocumentRecord] = []
    var searchQuery: String = ""
    var sortOrder: LibrarySortOrder
    var layoutStyle: LibraryLayoutStyle
    var preferences: ReadingPreferences

    /// Navigation path driving `NavigationStack` seamlessly from both taps and external "Open In" events.
    var navigationPath: [UUID] = []

    /// Error banner / alert state when an invalid file is opened.
    var activeAlertMessage: String?

    init(store: LibraryStore = LibraryStore()) {
        self.store = store
        self.sortOrder = store.sortOrder
        self.layoutStyle = store.layoutStyle
        self.preferences = store.preferences

        store.seedWelcomeDocumentIfNeeded()
        reloadDocuments()
    }

    var displayedDocuments: [DocumentRecord] {
        store.filteredDocuments(searchQuery: searchQuery, sortOrder: sortOrder)
    }

    func document(for id: UUID) -> DocumentRecord? {
        documents.first(where: { $0.id == id })
    }

    func resolveLoadURLs(for record: DocumentRecord) -> (fileURL: URL, readAccessDirectoryURL: URL) {
        store.resolveLoadURLs(for: record)
    }

    func resolveOriginalFileURL(for record: DocumentRecord) -> URL {
        store.resolveOriginalFileURL(for: record)
    }

    // MARK: - Preferences & View Settings

    func updatePreferences(_ mutate: (inout ReadingPreferences) -> Void) {
        var copy = preferences
        mutate(&copy)
        preferences = copy
        store.preferences = copy
    }

    func setSortOrder(_ order: LibrarySortOrder) {
        sortOrder = order
        store.sortOrder = order
    }

    func setLayoutStyle(_ style: LibraryLayoutStyle) {
        layoutStyle = style
        store.layoutStyle = style
    }

    // MARK: - Importing & External URLs

    func importURLs(_ urls: [URL], openFirstImported: Bool = false) {
        var firstImportedID: UUID?
        var lastError: Error?

        for url in urls {
            do {
                let record = try store.importItem(from: url)
                if firstImportedID == nil {
                    firstImportedID = record.id
                }
            } catch {
                lastError = error
            }
        }

        reloadDocuments()

        if let firstID = firstImportedID, openFirstImported {
            openDocument(id: firstID)
        } else if firstImportedID == nil, let error = lastError {
            activeAlertMessage = error.localizedDescription
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard url.isFileURL else { return }
        importURLs([url], openFirstImported: true)
    }

    func restoreWelcomeGuide() {
        if let record = store.seedWelcomeDocumentIfNeeded(force: true) {
            reloadDocuments()
            openDocument(id: record.id)
        }
    }

    // MARK: - Document Actions

    func openDocument(id: UUID) {
        store.markOpened(id: id)
        reloadDocuments()
        if navigationPath.last != id {
            navigationPath = [id]
        }
    }

    private var pendingProgressSaveTask: Task<Void, Never>?
    private var pendingProgressEntry: (id: UUID, progress: Double)?

    func updateReadingProgress(id: UUID, progress: Double) {
        let clamped = min(max(progress, 0.0), 1.0)
        pendingProgressEntry = (id, clamped)
        pendingProgressSaveTask?.cancel()
        pendingProgressSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            self?.flushPendingProgress()
        }
    }

    func flushPendingProgress() {
        pendingProgressSaveTask?.cancel()
        pendingProgressSaveTask = nil
        guard let pending = pendingProgressEntry else { return }
        pendingProgressEntry = nil
        store.updateReadingProgress(id: pending.id, progress: pending.progress)
        if let idx = documents.firstIndex(where: { $0.id == pending.id }) {
            documents[idx].readingProgress = pending.progress
        }
    }

    func resetReadingProgress(id: UUID) {
        if pendingProgressEntry?.id == id {
            pendingProgressEntry = nil
            pendingProgressSaveTask?.cancel()
        }
        store.updateReadingProgress(id: id, progress: 0.0)
        reloadDocuments()
    }

    func togglePin(id: UUID) {
        store.togglePin(id: id)
        reloadDocuments()
    }

    func renameDocument(id: UUID, newTitle: String) {
        store.renameDocument(id: id, newTitle: newTitle)
        reloadDocuments()
    }

    func deleteDocument(id: UUID) {
        navigationPath.removeAll(where: { $0 == id })
        store.deleteDocument(id: id)
        reloadDocuments()
    }

    private func reloadDocuments() {
        documents = store.documents
    }
}
