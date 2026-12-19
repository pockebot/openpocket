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
                #if OPENPOCKET_OFFLINE_PROBE
                if let id = ProbeView.requestID {
                    ProbeView(id: id)
                } else {
                    PocketHome()
                }
                #else
                PocketHome()
                #endif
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
        #if DEBUG && targetEnvironment(simulator)
        let directory = UITestIsolation.id.map { URL.cachesDirectory.appending(path: "OpenPocket-UI-" + $0) }
        let store = LocalWorkspace(directory: directory ?? .applicationSupportDirectory)
        #else
        let store = LocalWorkspace()
        #endif
        _workspace = State(initialValue: store)
        _session = State(initialValue: TaskSession(workspace: store))
    }

    var body: some View {
        TabView {
            #if OPENPOCKET_DEVICE_LAB
            if #available(iOS 27, *) {
                DeviceLabView()
                    .tabItem { Label("手机控制", systemImage: "iphone.gen3") }
            }
            #endif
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


#if DEBUG && targetEnvironment(simulator)
enum UITestIsolation {
    static let id = ProcessInfo.processInfo.environment["OPENPOCKET_UI_TEST_ID"]
        .flatMap(UUID.init(uuidString:))?.uuidString
}
#endif
