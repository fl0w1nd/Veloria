import SwiftUI

/// About tab showing app info and version.
struct AboutSettingsTab: View {
    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image("BrandIcon")
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)

            Text("Veloria")
                .font(.title.bold())

            Text(versionString)
                .font(.callout)
                .foregroundStyle(.secondary)

            Text(String(localized: "基于 aria2 的高性能下载管理器"))
                .font(.caption)
                .foregroundStyle(.tertiary)

            Divider()
                .frame(width: 200)

            VStack(spacing: 4) {
                Text("aria2 \(String(localized: "下载引擎"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Link(
                    "github.com/aria2/aria2",
                    destination: URL(string: "https://github.com/aria2/aria2")!
                )
                .font(.caption)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }
}
