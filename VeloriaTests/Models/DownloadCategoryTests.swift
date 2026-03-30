import Testing
import Foundation
@testable import Veloria

@Suite("DownloadCategory")
struct DownloadCategoryTests {
    @Test("initializes with correct values")
    func initialization() {
        let category = DownloadCategory(
            name: "Video",
            iconName: "film.fill",
            fileExtensions: "mp4,mkv,avi",
            sortOrder: 0
        )

        #expect(category.name == "Video")
        #expect(category.iconName == "film.fill")
        #expect(category.fileExtensions == "mp4,mkv,avi")
        #expect(category.sortOrder == 0)
        #expect(category.items.isEmpty)
    }

    @Test("parses extension list correctly")
    func extensionList() {
        let category = DownloadCategory(
            name: "Video",
            iconName: "film.fill",
            fileExtensions: "mp4, MKV, Avi",
            sortOrder: 0
        )

        #expect(category.extensionList == ["mp4", "mkv", "avi"])
    }

    @Test("default categories are well-formed")
    func defaultCategories() {
        let defaults = DownloadCategory.defaults

        #expect(defaults.count >= 6)
        for def in defaults {
            #expect(!def.name.isEmpty)
            #expect(!def.icon.isEmpty)
        }
    }
}
