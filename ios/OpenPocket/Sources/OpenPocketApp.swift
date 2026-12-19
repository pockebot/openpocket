import SwiftUI

@main
struct OpenPocketApp: App {
    @State private var workspace = LocalWorkspace()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WorkspaceView()
                .environment(workspace)
                .tint(.teal)
                .overlay {
                    if scenePhase != .active {
                        Color(uiColor: .systemBackground).ignoresSafeArea()
                            .overlay(Text("OpenPocket").font(.headline))
                    }
                }
        }
    }
}
