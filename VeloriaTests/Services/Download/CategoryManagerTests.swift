import Testing
import Foundation
@testable import Veloria

@Suite("CategoryManager")
struct CategoryManagerTests {
    @Test("categorizes video files")
    func videoCategory() {
        #expect(CategoryManager.categoryName(for: "movie.mp4") == "视频")
        #expect(CategoryManager.categoryName(for: "clip.mkv") == "视频")
        #expect(CategoryManager.categoryName(for: "recording.webm") == "视频")
    }

    @Test("categorizes audio files")
    func audioCategory() {
        #expect(CategoryManager.categoryName(for: "song.mp3") == "音乐")
        #expect(CategoryManager.categoryName(for: "album.flac") == "音乐")
    }

    @Test("categorizes image files")
    func imageCategory() {
        #expect(CategoryManager.categoryName(for: "photo.jpg") == "图片")
        #expect(CategoryManager.categoryName(for: "icon.png") == "图片")
        #expect(CategoryManager.categoryName(for: "banner.webp") == "图片")
    }

    @Test("categorizes document files")
    func documentCategory() {
        #expect(CategoryManager.categoryName(for: "report.pdf") == "文档")
        #expect(CategoryManager.categoryName(for: "notes.txt") == "文档")
        #expect(CategoryManager.categoryName(for: "data.xlsx") == "文档")
    }

    @Test("categorizes archive files")
    func archiveCategory() {
        #expect(CategoryManager.categoryName(for: "backup.zip") == "压缩包")
        #expect(CategoryManager.categoryName(for: "data.tar") == "压缩包")
        #expect(CategoryManager.categoryName(for: "package.7z") == "压缩包")
    }

    @Test("unknown extension falls back to default")
    func unknownCategory() {
        #expect(CategoryManager.categoryName(for: "mystery.xyz") == "其它")
        #expect(CategoryManager.categoryName(for: "noext") == "其它")
    }

    @Test("handles case insensitivity via lowercased extension")
    func caseInsensitive() {
        #expect(CategoryManager.categoryName(for: "FILE.MP4") == "视频")
        #expect(CategoryManager.categoryName(for: "Photo.PNG") == "图片")
    }
}
