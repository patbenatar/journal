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

/// A small "Saved" pill that floats in the bottom right for a moment after
/// writing is saved, then fades; "Not saved" stays until a retry succeeds.
/// It sits just above the keyboard while typing.
struct SavedPill: View {
    @Environment(SaveCenter.self) private var saves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSaved = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if saves.status == .failed {
                pill("Not saved", systemImage: "exclamationmark.circle", color: .rose)
                    .accessibilityIdentifier("save-failed")
            } else if showSaved {
                pill("Saved", systemImage: "checkmark", color: .sage)
                    .accessibilityIdentifier("save-saved")
            }
        }
        .animation(.easeOut(duration: 0.25), value: showSaved)
        .animation(.easeOut(duration: 0.25), value: saves.status)
        .task(id: saves.savedTick) {
            guard saves.savedTick > 0 else { return }
            showSaved = true
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeInOut(duration: 0.6)) { showSaved = false }
        }
        .allowsHitTesting(false)
    }

    private func pill(_ text: String, systemImage: String, color: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: .capsule)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
    }
}

extension View {
    /// Floats the save pill in the bottom-right corner of this screen.
    func savedPill() -> some View {
        overlay(alignment: .bottomTrailing) {
            SavedPill()
                .padding(.trailing, 16)
                .padding(.bottom, 12)
        }
    }
}
