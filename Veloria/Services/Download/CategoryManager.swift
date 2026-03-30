import Foundation
import SwiftData

/// Manages file type categories and auto-categorization.
@Observable
final class CategoryManager: Sendable {
    /// Default category mappings: extension → (category name, icon).
    private static let extensionMap: [String: String] = {
        var map: [String: String] = [:]
        for def in DownloadCategory.defaults where !def.extensions.isEmpty {
            for ext in def.extensions.split(separator: ",") {
                map[ext.trimmingCharacters(in: .whitespaces).lowercased()] = def.name
            }
        }
        return map
    }()

    /// Determine the category name for a given file name.
    static func categoryName(for fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return extensionMap[ext] ?? "其它"
    }

    /// Seed default categories into the model context if none exist.
    @MainActor
    static func seedDefaultCategories(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<DownloadCategory>()
        let existing = try context.fetchCount(descriptor)
        guard existing == 0 else { return }

        for (index, def) in DownloadCategory.defaults.enumerated() {
            let category = DownloadCategory(
                name: def.name,
                iconName: def.icon,
                fileExtensions: def.extensions,
                sortOrder: index
            )
            context.insert(category)
        }
        try context.save()
    }

    /// Find the matching category for a file in the database.
    @MainActor
    static func matchCategory(
        for fileName: String,
        in context: ModelContext
    ) throws -> DownloadCategory? {
        let name = categoryName(for: fileName)
        let descriptor = FetchDescriptor<DownloadCategory>(
            predicate: #Predicate { $0.name == name }
        )
        return try context.fetch(descriptor).first
    }
}
