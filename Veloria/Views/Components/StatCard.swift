import SwiftUI

/// Compact stat card with SF Symbol icon, numeric value, and label.
/// Designed for use in the flow panel's summary area.
struct StatCard: View {
    let icon: String
    let color: Color
    let value: String
    let label: String
    var isCompact: Bool = false

    var body: some View {
        VStack(spacing: isCompact ? 2 : 4) {
            Image(systemName: icon)
                .font(.system(size: isCompact ? 14 : 18))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)

            Text(value)
                .font(isCompact ? .caption : .callout)
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())

            Text(label)
                .font(.system(size: isCompact ? 9 : 10))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: isCompact ? 48 : 56)
        .padding(.vertical, isCompact ? 4 : 8)
        .padding(.horizontal, isCompact ? 6 : 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Horizontal key-value metadata row for task detail.
struct MetadataRow: View {
    let label: String
    let value: String
    var icon: String? = nil
    var valueColor: Color = .primary

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12)
            }

            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            Text(value)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
