import SwiftUI

@main
struct OpenPocketApp: App {
    init() {
        DeviceIntegration.configureNotifications()
    }

    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("--openpocket-acceptance") {
                AcceptanceView()
            } else {
                PocketHome()
            }
        }
    }
}

private struct PocketHome: View {
    @State private var workspace: LocalWorkspace
    @State private var session: TaskSession
    @State private var settings = ModelSettings()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = LocalWorkspace()
        _workspace = State(initialValue: store)
        _session = State(initialValue: TaskSession(workspace: store))
    }

    var body: some View {
        TabView {
            TaskView()
                .tabItem { Label("助手", systemImage: "sparkles") }
            WorkspaceView()
                .tabItem { Label("口袋", systemImage: "tray.full.fill") }
        }
        .environment(workspace)
        .environment(session)
        .environment(settings)
        .tint(Palette.accent)
        .overlay {
            if scenePhase != .active {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay(Text("OpenPocket").font(.headline))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { session.backgrounded() }
        }
    }
}
