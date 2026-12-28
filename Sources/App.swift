import SwiftUI
import AVFoundation

@main
struct KameraApp: App {
    @StateObject private var look = LookState()
    @StateObject private var prefs = Prefs()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(look: look, prefs: prefs)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}

/// Pembungkus agar CameraEngine dibuat sekali, setelah look dan prefs tersedia.
struct RootView: View {
    @ObservedObject var look: LookState
    @ObservedObject var prefs: Prefs
    @StateObject private var holder = EngineHolder()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let e = holder.engine {
                CameraView(engine: e, look: look, prefs: prefs)
            } else {
                Color.black
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if holder.engine == nil {
                holder.engine = CameraEngine(look: look, prefs: prefs)
                holder.engine?.start()
            }
        }
        .onChange(of: phase) {
            guard let e = holder.engine else { return }
            if phase == .active { e.start() } else if phase == .background { e.stop() }
        }
    }
}

final class EngineHolder: ObservableObject {
    @Published var engine: CameraEngine?
}
