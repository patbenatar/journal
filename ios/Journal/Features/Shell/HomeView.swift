import SwiftUI

enum Route: Hashable {
    case past
    case day(DayDate)
}

/// Today is where the app lives. Past days and Settings are rare visits, so
/// they wait behind one "…" menu in the toolbar, beside + and show-all.
struct HomeView: View {
    @Environment(Session.self) private var session
    @Environment(SaveCenter.self) private var saves
    @State private var path: [Route] = []
    @State private var showingSettings = false

    var body: some View {
        NavigationStack(path: $path) {
            DayView(date: session.today, today: session.today, client: session.client, center: saves)
                .id(session.today)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        AppMenu(onPast: { path.append(.past) }, onSettings: { showingSettings = true })
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .past:
                        PastDaysView { date in path.append(.day(date)) }
                    case .day(let date):
                        DayView(date: date, today: session.today, client: session.client, center: saves)
                    }
                }
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .task { openUITestRoute() }
    }

    private func openUITestRoute() {
        switch UITestLaunch.route {
        case "past": path = [.past]
        case "settings": showingSettings = true
        case let route? where route.hasPrefix("day:"):
            if let date = DayDate(String(route.dropFirst(4))) { path = [.past, .day(date)] }
        default: break
        }
    }
}

/// The one way to Past days and Settings, in the toolbar's glass bubble.
struct AppMenu: View {
    let onPast: () -> Void
    let onSettings: () -> Void

    var body: some View {
        Menu {
            Button("Past days", systemImage: "book", action: onPast)
            Button("Settings", systemImage: "slider.horizontal.3", action: onSettings)
        } label: {
            Label("Menu", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("app-menu")
    }
}

/// The middle of the navigation bar: "Saved" for a moment after writing is
/// saved, "Not saved" until a retry succeeds, and otherwise `title` (when
/// there is one to show). It stays in view above the keyboard.
struct SaveStatusTitle: View {
    var title: String?
    @Environment(SaveCenter.self) private var saves
    @State private var showSaved = false

    var body: some View {
        ZStack {
            if saves.status == .failed {
                Label("Not saved. Trying again…", systemImage: "exclamationmark.circle")
                    .foregroundStyle(Color.rose)
                    .accessibilityIdentifier("save-failed")
            } else if showSaved {
                Label("Saved", systemImage: "checkmark")
                    .foregroundStyle(Color.sage)
                    .accessibilityIdentifier("save-saved")
            } else if let title {
                Text(title).font(.serif(17)).foregroundStyle(Color.ink)
            }
        }
        .font(.system(size: 14))
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.35), value: showSaved)
        .animation(.easeInOut(duration: 0.35), value: saves.status)
        .animation(.easeInOut(duration: 0.35), value: title)
        .task(id: saves.savedTick) {
            guard saves.savedTick > 0 else { return }
            showSaved = true
            try? await Task.sleep(for: .seconds(1))
            showSaved = false
        }
    }
}
