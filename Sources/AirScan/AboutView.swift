import SwiftUI
import AirScanCore

/// Placeholder replaced by the subagent build.
struct AboutView: View {
    var body: some View {
        VStack {
            Text(AppInfo.name).font(.display(24))
            Text("About").foregroundStyle(Palette.textSecondary)
        }
        .frame(width: 580, height: 660)
        .background(AppBackground())
    }
}
