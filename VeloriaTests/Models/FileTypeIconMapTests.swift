import Testing
import SwiftUI
@testable import Veloria

@Suite("FileTypeIconMap")
struct FileTypeIconMapTests {
    @Test("maps video extensions to film icon")
    func videoExtensions() {
        for ext in ["mp4", "mkv", "avi", "mov", "webm"] {
            let (name, _) = FileTypeIconMap.icon(for: ext)
            #expect(name == "film.fill", "Expected film.fill for .\(ext)")
        }
    }

    @Test("maps audio extensions to music icon")
    func audioExtensions() {
        for ext in ["mp3", "flac", "wav", "m4a"] {
            let (name, _) = FileTypeIconMap.icon(for: ext)
            #expect(name == "music.note", "Expected music.note for .\(ext)")
        }
    }

    @Test("maps image extensions to photo icon")
    func imageExtensions() {
        for ext in ["jpg", "png", "gif", "webp"] {
            let (name, _) = FileTypeIconMap.icon(for: ext)
            #expect(name == "photo.fill", "Expected photo.fill for .\(ext)")
        }
    }

    @Test("unknown extension returns default icon")
    func unknownExtension() {
        let (name, _) = FileTypeIconMap.icon(for: "xyz123")
        #expect(name == "doc.fill")
    }

    @Test("each category has a distinct color")
    func distinctColors() {
        let video = FileTypeIconMap.icon(for: "mp4").1
        let audio = FileTypeIconMap.icon(for: "mp3").1
        let image = FileTypeIconMap.icon(for: "png").1
        let pdf = FileTypeIconMap.icon(for: "pdf").1

        #expect(video != audio)
        #expect(audio != image)
        #expect(image != pdf)
    }
}
