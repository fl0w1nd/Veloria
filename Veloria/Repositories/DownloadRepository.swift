import Foundation
import SwiftData

/// Centralizes all SwiftData persistence operations for download tasks.
///
/// This replaces the scattered `ModelContext` calls previously spread across
/// `DownloadService`, `ContentView`, and view models. Writes are low-frequency
/// projections from `DownloadRuntimeStore`, not high-frequency poll-driven.
@MainActor
class DownloadRepository {

    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Match a download category by file name.
    func matchCategory(for fileName: String) throws -> DownloadCategory? {
        try CategoryManager.matchCategory(for: fileName, in: modelContext)
    }

    /// Seed default categories if none exist.
    func seedDefaultCategories() throws {
        try CategoryManager.seedDefaultCategories(in: modelContext)
    }

    // MARK: - Read

    /// Load all persisted download records (startup hydration).
    func loadAll() throws -> [DownloadItem] {
        var descriptor = FetchDescriptor<DownloadItem>()
        descriptor.sortBy = [SortDescriptor(\DownloadItem.createdAt, order: .reverse)]
        return try modelContext.fetch(descriptor)
    }

    /// Fetch a single item by its stable UUID.
    func fetchItem(id: UUID) throws -> DownloadItem? {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.id == id }
        )
        return try modelContext.fetch(descriptor).first
    }

    /// Fetch a single item by its aria2 GID.
    func fetchItem(gid: String) throws -> DownloadItem? {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.aria2Gid == gid }
        )
        return try modelContext.fetch(descriptor).first
    }

    /// Fetch items matching specific statuses.
    func fetchItems(withStatus rawValue: String) throws -> [DownloadItem] {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == rawValue }
        )
        return try modelContext.fetch(descriptor)
    }

    /// Fetch all completed and failed items for history cleanup.
    func fetchHistoryItems() throws -> [DownloadItem] {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate {
                $0.statusRawValue == "completed" || $0.statusRawValue == "failed"
            }
        )
        return try modelContext.fetch(descriptor)
    }

    /// Fetch pending items that have no aria2 GID (orphans).
    func fetchOrphanedPendingItems() throws -> [DownloadItem] {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == "pending" && $0.aria2Gid == nil }
        )
        return try modelContext.fetch(descriptor)
    }

    /// Fetch items that were downloading or queued (for restart reconciliation).
    func fetchActiveOrQueuedItems() throws -> [DownloadItem] {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate {
                $0.statusRawValue == "downloading" || $0.statusRawValue == "queued"
            }
        )
        return try modelContext.fetch(descriptor)
    }

    /// Fetch all categories sorted by sortOrder.
    func fetchCategories() throws -> [DownloadCategory] {
        var descriptor = FetchDescriptor<DownloadCategory>()
        descriptor.sortBy = [SortDescriptor(\DownloadCategory.sortOrder)]
        return try modelContext.fetch(descriptor)
    }

    // MARK: - Write

    /// Insert a new download record and save.
    func insert(_ item: DownloadItem) throws {
        modelContext.insert(item)
        try modelContext.save()
    }

    /// Delete a download record, optionally removing the file on disk.
    func delete(_ item: DownloadItem, deleteFile: Bool) throws {
        if deleteFile {
            let fm = FileManager.default
            let filePath = (item.saveDirectory as NSString)
                .appendingPathComponent(item.fileName)
            try? fm.removeItem(atPath: filePath)
            try? fm.removeItem(atPath: filePath + ".aria2")
        }
        modelContext.delete(item)
        try modelContext.save()
    }

    /// Delete a download record by UUID.
    func delete(id: UUID, deleteFile: Bool) throws {
        guard let item = try fetchItem(id: id) else { return }
        try delete(item, deleteFile: deleteFile)
    }

    /// Delete multiple items in one save pass.
    func delete(_ items: [DownloadItem], deleteFile: Bool) throws {
        for item in items {
            if deleteFile {
                let fm = FileManager.default
                let filePath = (item.saveDirectory as NSString)
                    .appendingPathComponent(item.fileName)
                try? fm.removeItem(atPath: filePath)
                try? fm.removeItem(atPath: filePath + ".aria2")
            }
            modelContext.delete(item)
        }
        try modelContext.save()
    }

    /// Save pending changes.
    func save() throws {
        try modelContext.save()
    }

    // MARK: - Projection

    /// Project runtime state onto a persisted record.
    /// Only updates fields that the persistence layer cares about;
    /// transient fields like `speed` are intentionally skipped.
    func projectFromRuntime(_ state: TaskRuntimeState) throws {
        guard let item = try fetchItem(id: state.id) else { return }
        item.status = state.status
        item.downloadedBytes = state.downloadedBytes
        if let total = state.totalBytes, total > 0 {
            item.totalBytes = total
        }
        item.aria2Gid = state.aria2Gid
        item.fileName = state.fileName
        item.saveDirectory = state.saveDirectory
        item.retryCount = state.retryCount
        item.completedAt = state.completedAt
    }

    /// Batch-project a set of tasks from the runtime store.
    func projectBatch(from store: DownloadRuntimeStore, ids: Set<UUID>) throws {
        for id in ids {
            guard let state = store.task(for: id) else { continue }
            try projectFromRuntime(state)
        }
        try modelContext.save()
    }

    // MARK: - Settings

    /// Read current AppSettings (convenience pass-through).
    func currentSettings() throws -> AppSettings? {
        try AppSettings.current(in: modelContext)
    }
}
