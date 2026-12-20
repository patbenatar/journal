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
            DayView(date: session.today, today: session.today, saves: saves,
                    menu: AppMenu(onPast: { path.append(.past) }, onSettings: { showingSettings = true }))
                .id(session.today)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .past:
                        PastDaysView { date in path.append(.day(date)) }
                    case .day(let date):
                        DayView(date: date, today: session.today, saves: saves)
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

/// Saving is silent. Offline, a quiet pill in the bottom right says so
/// (changes are kept on the device and sent later). Only when the server
/// keeps refusing (several attempts in a row, see SaveCenter) does a "Not
/// saved yet" one appear, and it stays until a retry gets through.
struct SavedPill: View {
    @Environment(SaveCenter.self) private var saves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            switch saves.status {
            case .offline:
                pill("Offline. Your changes are kept here.", systemImage: "icloud.slash", color: Color.soft)
                    .accessibilityIdentifier("offline")
            case .failed:
                pill("Not saved yet. Still trying.", systemImage: "exclamationmark.circle", color: Color.rose)
                    .accessibilityIdentifier("save-failed")
            default:
                EmptyView()
            }
            // UI tests can't see a save otherwise.
            if AppEnvironment.isUITesting {
                if saves.savedTick > 0 {
                    Text("Saved").font(.system(size: 2)).opacity(0.02).accessibilityIdentifier("save-saved")
                }
                Text("\(saves.ops.count)").font(.system(size: 2)).opacity(0.02).accessibilityIdentifier("sync-pending")
            }
        }
        .animation(.easeOut(duration: 0.25), value: saves.status)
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
            .accessibilityElement(children: .combine)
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
