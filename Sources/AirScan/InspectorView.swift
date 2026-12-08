import SwiftUI
import AirScanCore

/// Placeholder replaced by the streaming subagent build. Kept minimal so the
/// package compiles while the real inspector is written in its own sandbox.
struct InspectorView: View {
    var model: AppModel

    var body: some View {
        VStack {
            Text("Inspector")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ink.opacity(0.55))
    }
}
