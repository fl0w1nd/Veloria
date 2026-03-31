import AppKit
import SwiftUI

/// Custom header bar for the download list area, hosting a native
/// NSSearchField positioned at the trailing edge.
struct DownloadListHeaderView: View {
    @Binding var searchText: String

    var body: some View {
        HStack {
            Spacer()
            NativeSearchField(
                text: $searchText,
                placeholder: String(localized: "搜索下载")
            )
            .frame(width: 240, height: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

// MARK: - Native Search Field

/// NSViewRepresentable wrapper around NSSearchField for pixel-perfect
/// macOS search field appearance (rounded bezel, magnifying glass, cancel button).
struct NativeSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let searchField = NSSearchField(frame: .zero)
        searchField.delegate = context.coordinator
        searchField.controlSize = .regular
        searchField.sendsSearchStringImmediately = true
        searchField.placeholderString = placeholder
        searchField.focusRingType = .default
        return searchField
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let searchField = notification.object as? NSSearchField else { return }
            text.wrappedValue = searchField.stringValue
        }
    }
}
