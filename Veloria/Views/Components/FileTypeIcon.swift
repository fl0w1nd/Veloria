import SwiftUI

/// Displays a colorful icon based on file extension.
struct FileTypeIcon: View {
    let fileName: String

    private var fileExtension: String {
        (fileName as NSString).pathExtension.lowercased()
    }

    private var iconInfo: (name: String, color: Color) {
        FileTypeIconMap.icon(for: fileExtension)
    }

    var body: some View {
        Image(systemName: iconInfo.name)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(iconInfo.color)
    }
}

// MARK: - FileTypeIconMap

/// Maps file extensions to SF Symbol names and colors.
enum FileTypeIconMap {
    static func icon(for ext: String) -> (name: String, color: Color) {
        switch ext {
        // Video
        case "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm", "m4v", "ts":
            ("film.fill", .purple)
        // Audio
        case "mp3", "flac", "aac", "ogg", "wav", "wma", "m4a", "opus", "aiff":
            ("music.note", .pink)
        // Images
        case "jpg", "jpeg", "png", "gif", "bmp", "svg", "webp", "heic", "avif", "tiff":
            ("photo.fill", .orange)
        // Documents
        case "pdf":
            ("doc.richtext.fill", .red)
        case "doc", "docx", "rtf", "pages":
            ("doc.text.fill", .blue)
        case "xls", "xlsx", "csv", "numbers":
            ("tablecells.fill", .green)
        case "ppt", "pptx", "keynote":
            ("rectangle.stack.fill", .orange)
        case "txt", "md":
            ("doc.plaintext.fill", .gray)
        // Archives
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "zst":
            ("archivebox.fill", .brown)
        // Disk images & apps
        case "dmg", "iso":
            ("opticaldiskmedia.fill", .indigo)
        case "pkg", "app":
            ("app.gift.fill", .teal)
        case "exe", "msi":
            ("desktopcomputer", .gray)
        // Code
        case "swift", "js", "py", "rb", "go", "rs", "java", "c", "cpp", "h":
            ("chevron.left.forwardslash.chevron.right", .cyan)
        // Fonts
        case "ttf", "otf", "woff", "woff2":
            ("textformat.size", .mint)
        // Default
        default:
            ("doc.fill", .secondary)
        }
    }
}
