import SwiftUI
import AirScanCore

struct RootView: View {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var settings = AppSettings.shared

    var body: some View {
        ZStack {
            AppBackground()

            HStack(spacing: 0) {
                SidebarView(model: model) {
                    openAbout()
                }
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(message: toast)
                    .padding(.bottom, 46)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: Metrics.minimumWindowWidth(scale: chromeScale, inspectorVisible: model.inspectorVisible),
               minHeight: 640 * min(chromeScale, 1.2))
        .environment(\.textScale, settings.textScale)
        .onReceive(NotificationCenter.default.publisher(for: .airScanShowAbout)) { _ in
            openAbout()
        }
        .sheet(isPresented: Binding(get: { model.showShortcuts },
                                    set: { model.showShortcuts = $0 })) {
            ShortcutsView()
        }
        .sheet(isPresented: Binding(get: { model.showWhatsNew },
                                    set: { model.showWhatsNew = $0 })) {
            WhatsNewView(model: model)
        }
    }

    /// Chrome widths follow the text size, so the window minimum must too.
    private var chromeScale: CGFloat { max(1, settings.textScale) }

    private var content: some View {
        HStack(spacing: 0) {
            Group {
                switch model.section {
                case .networks:
                    NetworksView(model: model)
                case .channels:
                    ChannelsView(model: model)
                case .speedTest:
                    SpeedTestView(preview: model.speedTestPreview,
                                  previewUpdates: model.speedTestPreviewUpdates,
                                  showsOptions: model.speedTestPreviewShowsOptions,
                                  showsServerMenu: model.speedTestPreviewShowsServerMenu,
                                  previewMLabServers: model.speedTestPreviewMLabServers,
                                  model: model)
                case .after:
                    BeforeAfterView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if model.section == .networks && model.inspectorVisible {
                Hairline(vertical: true)
                InspectorView(model: model)
                    .frame(width: Metrics.inspectorWidth * chromeScale)
            }
        }
    }

    private func openAbout() {
        openWindow(id: "about")
    }
}

struct ToastView: View {
    var message: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .scalableFont(11, .semibold)
                .foregroundStyle(Palette.mint)
            Text(message)
                .scalableFont(11.5, .medium)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.96))
        )
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
    }
}
