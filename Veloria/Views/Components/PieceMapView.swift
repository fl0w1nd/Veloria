import SwiftUI

/// Visualizes aria2's bitfield as a grid of small colored rectangles.
///
/// Each cell represents one piece:
/// - **Blue**: downloaded
/// - **Gray (translucent)**: pending
///
/// Designed for embedding in the task detail flow panel.
/// Parent must provide a fixed height; the grid fills available space.
struct PieceMapView: View {
    let bitfield: String
    let totalPieces: Int
    var cellSize: CGFloat = 3
    var spacing: CGFloat = 1

    private var pieces: [Bool] {
        BitfieldParser.parse(bitfield, totalPieces: totalPieces)
    }

    private var completedCount: Int {
        pieces.filter(\.self).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            pieceHeader

            if totalPieces > 0 {
                pieceGrid
            }
        }
    }

    private var pieceHeader: some View {
        HStack(spacing: 4) {
            Label(
                String(localized: "分片"),
                systemImage: "square.grid.3x3.fill"
            )
            .font(.caption2)
            .foregroundStyle(.secondary)

            Spacer()

            Text(
                String(
                    format: String(localized: "%@/%@"),
                    "\(completedCount)",
                    "\(totalPieces)"
                )
            )
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
    }

    private var pieceGrid: some View {
        GeometryReader { geo in
            let cols = max(1, Int(geo.size.width / (cellSize + spacing)))
            let piecesToDraw = pieces

            Canvas { context, size in
                let visibleRowCount = max(1, Int(size.height / (cellSize + spacing)))
                for (index, isDone) in piecesToDraw.enumerated() {
                    let col = index % cols
                    let row = index / cols
                    // Stop drawing beyond visible rows
                    guard row < visibleRowCount else { break }
                    let x = CGFloat(col) * (cellSize + spacing)
                    let y = CGFloat(row) * (cellSize + spacing)
                    let rect = CGRect(x: x, y: y, width: cellSize, height: cellSize)

                    let color: Color = isDone ? .blue : .gray.opacity(0.25)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: 0.5),
                        with: .color(color)
                    )
                }
            }
        }
        .clipped()
    }
}
