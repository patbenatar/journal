import SwiftUI

@main
struct JournalApp: App {
    @State private var session = Session()
    @State private var saves = SaveCenter()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(saves)
                .preferredColorScheme(AppEnvironment.uiTestColorScheme)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                // Don't lose a word: send pending edits before iOS suspends us.
                saves.flushAll()
            case .active:
                // Catch a new day (the app can stay open past midnight).
                if session.state == .signedIn { Task { await session.loadMe() } }
            @unknown default:
                break
            }
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ZStack {
                    Color.base.ignoresSafeArea()
                    HorizonView().frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea()
                }
            case .signedOut:
                SignInView()
            case .failed:
                ZStack {
                    Color.base.ignoresSafeArea()
                    EmptyPage(title: "Your journal didn't load.", message: "Check your connection, then try again.", action: "Try again") {
                        Task { await session.loadMe() }
                    }
                    .padding(.horizontal, 24)
                }
            case .signedIn:
                HomeView()
            }
        }
        .tint(Color.sage)
        .task { await session.restore() }
        .animation(Motion.gentle, value: session.state)
    }
}
