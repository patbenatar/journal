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
            DayView(date: session.today, today: session.today, client: session.client, center: saves,
                    menu: AppMenu(onPast: { path.append(.past) }, onSettings: { showingSettings = true }))
                .id(session.today)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .past:
                        PastDaysView { date in path.append(.day(date)) }
                    case .day(let date):
                        DayView(date: date, today: session.today, client: session.client, center: saves)
                    }
                }
        }
        .savedPill()
        .sheet(isPresented: $showingSettings) { SettingsView().savedPill() }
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

/// Saving is silent. Only when it keeps failing (several attempts in a row,
/// see FieldSaver) does a "Not saved" pill appear in the bottom right, above
/// the keyboard, and it stays until a retry gets through.
struct SavedPill: View {
    @Environment(SaveCenter.self) private var saves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if saves.status == .failed {
                Label("Not saved. Check your connection.", systemImage: "exclamationmark.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.rose)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: .capsule)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("save-failed")
            }
            // UI tests can't see a save otherwise.
            if AppEnvironment.isUITesting && saves.savedTick > 0 {
                Text("Saved").font(.system(size: 2)).opacity(0.02).accessibilityIdentifier("save-saved")
            }
        }
        .animation(.easeOut(duration: 0.25), value: saves.status == .failed)
        .allowsHitTesting(false)
    }
}

extension View {
    /// Floats the "Not saved" pill in the bottom-right corner of this screen.
    func savedPill() -> some View {
        overlay(alignment: .bottomTrailing) {
            SavedPill()
                .padding(.trailing, 16)
                .padding(.bottom, 12)
        }
    }
}
