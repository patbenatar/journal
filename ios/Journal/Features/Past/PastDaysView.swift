import SwiftUI

/// Every page you've written, newest first, grouped by month.
struct PastDaysView: View {
    let openDay: (DayDate) -> Void
    @Environment(Session.self) private var session
    @State private var entries: [EntrySummary]?
    @State private var hasMore = false
    @State private var loadingMore = false
    @State private var failed = false
    @State private var choosingDate = false

    var body: some View {
        List {
            if failed {
                EmptyPage(title: "Your pages didn't load.", message: "They'll open when you're back online.", action: "Try again") {
                    Task { await load() }
                }
                .listRowBackground(Color.clear)
            } else if let entries, entries.isEmpty {
                EmptyPage(title: "Nothing here yet.", message: "Each day you write will gather here.")
                    .listRowBackground(Color.clear)
            } else if let entries {
                ForEach(months(entries), id: \.title) { month in
                    Section {
                        ForEach(month.entries) { entry in
                            Button { open(entry.date) } label: { PastDayRow(entry: entry) }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.surface)
                                .accessibilityIdentifier("past-day-\(entry.date)")
                                .onAppear { if entry == entries.last { Task { await loadMore() } } }
                        }
                    } header: {
                        Text(month.title)
                            .font(.serif(17))
                            .foregroundStyle(Color.soft)
                            .textCase(nil)
                            .accessibilityIdentifier("past-month")
                    }
                }
                if loadingMore {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
            } else {
                PageSkeleton().listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .readableList()
        .scrollContentBackground(.hidden)
        .background(Color.base.ignoresSafeArea())
        .navigationTitle("Past days")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Go to a date", systemImage: "calendar") { choosingDate = true }
                    .accessibilityIdentifier("go-to-date")
            }
        }
        .sheet(isPresented: $choosingDate) {
            DateChooser(today: session.today) { date in
                choosingDate = false
                open(date.iso)
            }
            .presentationDetents([.medium, .large])
        }
        .refreshable { await load() }
        .task { if entries == nil { await load() } }
    }

    private func open(_ iso: String) {
        guard let date = DayDate(iso) else { return }
        openDay(date)
    }

    /// The latest pages, kept on the device so the list opens offline.
    private static let keptName = "past-days"

    private func load() async {
        if entries == nil, let kept: EntriesPage = session.store.load(Self.keptName) {
            entries = kept.entries
            hasMore = kept.hasMore
        }
        do {
            let page: EntriesPage = try await session.saves.fetch("/api/entries")
            entries = page.entries
            hasMore = page.hasMore
            failed = false
            session.store.save(page, Self.keptName)
        } catch APIError.unauthenticated {
            session.signOutLocally()
        } catch {
            if entries == nil { failed = true }
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = entries?.last else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let page: EntriesPage = try? await session.saves.fetch("/api/entries?before=\(last.date)") {
            entries?.append(contentsOf: page.entries)
            hasMore = page.hasMore
        }
    }

    private struct Month { let title: String; var entries: [EntrySummary] }

    private func months(_ entries: [EntrySummary]) -> [Month] {
        var months: [Month] = []
        for entry in entries {
            let title = DayDate(entry.date)?.monthTitle ?? ""
            if months.last?.title == title { months[months.count - 1].entries.append(entry) } else { months.append(Month(title: title, entries: [entry])) }
        }
        return months
    }
}

struct PastDayRow: View {
    let entry: EntrySummary

    var body: some View {
        let day = DayDate(entry.date)
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 4) {
                Text("\(day?.day ?? 0)")
                    .font(.serif(26, weight: .light))
                    .foregroundStyle(Color.ink)
                Text(day?.shortWeekday ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.soft)
            }
            .frame(width: 38)

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.excerpt.isEmpty ? "Nothing written yet" : entry.excerpt)
                    .font(.system(size: 16, design: .serif))
                    .italic(entry.excerpt.isEmpty)
                    .foregroundStyle(entry.excerpt.isEmpty ? Color.faint : Color.ink)
                    .lineLimit(2)
                    .lineSpacing(3)
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.soft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        var parts = ["\(entry.answered) of \(entry.total) answered"]
        if entry.words > 0 { parts.append("\(entry.words) \(entry.words == 1 ? "word" : "words")") }
        return parts.joined(separator: ", ")
    }
}

/// Pick any day up to today.
struct DateChooser: View {
    let today: DayDate
    let choose: (DayDate) -> Void
    @State private var selection = Date()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: $selection, in: ...today.date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Color.sage)
                .padding(.horizontal)
                .navigationTitle("Go to a date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Open", systemImage: "checkmark") { choose(DayDate(selection)) }
                            .accessibilityIdentifier("open-date")
                    }
                }
        }
    }
}
