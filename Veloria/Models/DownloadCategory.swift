import Foundation
import SwiftData

/// Represents a file type category for organizing downloads.
@Model
final class DownloadCategory {
    @Attribute(.unique)
    var id: UUID

    /// Category display name
    var name: String

    /// SF Symbol name for this category
    var iconName: String

    /// Comma-separated file extensions belonging to this category
    var fileExtensions: String

    /// Sort order for sidebar display
    var sortOrder: Int

    @Relationship(deleteRule: .nullify, inverse: \DownloadItem.category)
    var items: [DownloadItem]

    var extensionList: [String] {
        fileExtensions
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    }

    init(
        name: String,
        iconName: String,
        fileExtensions: String,
        sortOrder: Int
    ) {
        self.id = UUID()
        self.name = name
        self.iconName = iconName
        self.fileExtensions = fileExtensions
        self.sortOrder = sortOrder
        self.items = []
    }
}

// MARK: - Default Categories

extension DownloadCategory {
    /// Seed data for first launch
    static let defaults: [(name: String, icon: String, extensions: String)] = [
        ("视频", "film.fill", "mp4,mkv,avi,mov,wmv,flv,webm,m4v,mpg,mpeg,3gp,ts"),
        ("音乐", "music.note", "mp3,flac,aac,ogg,wav,wma,m4a,opus,aiff,alac"),
        ("图片", "photo.fill", "jpg,jpeg,png,gif,bmp,svg,webp,ico,tiff,heic,heif,avif"),
        ("文档", "doc.text.fill", "pdf,doc,docx,xls,xlsx,ppt,pptx,txt,rtf,csv,md,pages,numbers,keynote"),
        ("压缩包", "archivebox.fill", "zip,rar,7z,tar,gz,bz2,xz,zst,dmg,iso"),
        ("应用", "app.gift.fill", "dmg,pkg,app,exe,msi,deb,rpm,appimage"),
        ("其它", "questionmark.folder.fill", ""),
    ]
}
