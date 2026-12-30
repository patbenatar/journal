import SwiftUI
import UIKit

/// Where the keyboard's cursor is on the day page.
enum DayFocus: Hashable {
    case response(Int)
    case body(Int)
    case notes
}

/// How far the page has scrolled. Only the horizon reads it, so scrolling
/// redraws the sky and nothing else.
@MainActor
@Observable
final class ScrollTracker {
    var offset: CGFloat = 0
}

/// A day's page: the date over the horizon, the day's line (renewals and
/// questions finishing onto it, see DayHorizon.swift), the renewals, then its
/// cards. One question is open at a time, floating between a pile of stacked cards above it and one
/// below; cards never change order. Or every card open at once.
///
/// Opening a card is one motion: the card grows in place while the page
/// glides it to its top. The keyboard never moves the page (see `open`);
/// only writing past the keyboard does (see `CaretFollower`).
struct DayView: View {
    @State private var model: DayModel
    @Environment(Session.self) private var session
    @Environment(SaveCenter.self) private var saves
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focus: DayFocus?
    @State private var scroll = ScrollTracker()
    /// The status bar and toolbar sit in a column at the side (see
    /// `onSideColumnChange`): then there's no bar across the top at all.
    @State private var sideColumn = false
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var viewportHeight: CGFloat = 0
    /// The scroll view's top and bottom insets as they are now (the bottom
    /// one grows with the keyboard).
    @State private var insets = EdgeInsets()
    /// Where the open card lands, shared with the scroll stop so a glide
    /// started in the same moment as the card opens isn't held to the old one.
    @State private var stop = ScrollStop()
    /// The hour the page's colours follow; moves on every minute.
    @State private var hour = Sky.hour()
    @Environment(\.colorScheme) private var scheme
    @State private var flights = HorizonFlights()

    private var palette: DayPalette { DayPalette.at(hour: hour, dark: scheme == .dark) }
    private var look: HorizonLook { HorizonLook.of(model, hour: hour, dark: scheme == .dark) }

    /// Today's page carries the app menu (Past days, Settings) as the last
    /// toolbar icon; past pages don't.
    private let menu: AppMenu?

    init(date: DayDate, today: DayDate, saves: SaveCenter, menu: AppMenu? = nil) {
        _model = State(initialValue: DayModel(date: date, today: today, saves: saves))
        self.menu = menu
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.date.title)
                    .font(.serif(30, weight: .light))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("day-title")
                    .padding(.top, HorizonView.titleInset)
                    .padding(.bottom, 24)

                if model.state == .ready && model.horizonTotal > 0 {
                    HorizonLine(model: model, flights: flights, look: look)
                        .padding(.top, -10)
                        .padding(.bottom, model.renewals.isEmpty ? 16 : 2)
                }
                if model.state == .ready && !model.renewals.isEmpty {
                    RenewalsSection(model: model, flights: flights)
                        .padding(.bottom, 18)
                }

                content
            }
            .padding(.horizontal, 20)
            .padding(.bottom, bottomRoom)
            .coordinateSpace(.named(DayCards.page))
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { [flights] in flights.pageOrigin = $0 }
            // Marks gliding up to the line, over everything on the page.
            .overlay(alignment: .topLeading) { HorizonFlightsLayer(flights: flights, model: model, look: look) }
            // Only the page scrolls, never the writing inside a card.
            .background(PageOwnsScrolling())
        }
        .scrollPosition($scrollPosition)
        .scrollTargetBehavior(StopAtLastCard(room: bottomRoom, stop: stop, insets: insets))
        .onChange(of: openLanding, initial: true) { _, new in stop.landing = new }
        .onScrollGeometryChange(for: EdgeInsets.self) { $0.contentInsets } action: { _, new in insets = new }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { [scroll] _, new in
            scroll.offset = new
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, new in
            // Measured without the keyboard, so the room doesn't shrink as it rises.
            if new > viewportHeight { viewportHeight = new }
        }
        // One centred column on wide screens; the sky stays edge to edge.
        .readableColumn()
        .background(alignment: .top) { HorizonView(scroll: scroll, followsDay: true).ignoresSafeArea(edges: [.top, .horizontal]) }
        .background(palette.base.ignoresSafeArea())
        .environment(\.dayPalette, palette)
        .environment(\.horizonLook, look)
        .environment(\.horizonFlights, flights)
        .tint(palette.accent)
        .toolbar { toolbar }
        .navigationBarTitleDisplayMode(.inline)
        // With the actions in a side column, the bar across the top holds
        // nothing: no strip, no blur, the page runs up under the status area.
        .scrollEdgeEffectHidden(sideColumn, for: .top)
        .toolbarBackgroundVisibility(sideColumn ? .hidden : .automatic, for: .navigationBar)
        .onSideColumnChange { sideColumn = $0 }
        .task {
            model.onUnauthenticated = { session.signOutLocally() }
            await model.load()
        }
        .task(id: model.hasPending) { await model.pollWhilePending() }
        // Changes made offline have reached the server: show its page.
        .onChange(of: saves.syncedTick) { Task { await model.load() } }
        .task {
            // The colours drift so slowly that a minute's step can't be seen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                hour = Sky.hour()
            }
        }
        .onAppear { KeyboardFrame.shared.start() }
        // As an answer grows past the keyboard, keep the words being written
        // in view (after the keystroke has been laid out).
        .onChange(of: focusedText) {
            Task { @MainActor in
                if let field = UIResponder.current as? UITextView { PageOwnsScrolling.tame(in: field) }
                guard let distance = CaretFollower.distance() else { return }
                Motion.animate(reduceMotion, Motion.follow) {
                    scrollPosition.scrollTo(y: scroll.offset + distance)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                hour = Sky.hour()
                Task { await model.load() }
            } else if phase == .background {
                // Leaving the app: answers with a few words count.
                model.finishAnsweredQuietly()
            }
        }
        // So does leaving the page.
        .onDisappear { model.finishAnsweredQuietly() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.state == .ready {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Add your own question", systemImage: "plus") {
                    Task { await addQuestion() }
                }
                .accessibilityIdentifier("add-prompt")
                .tint(palette.accent)

                Button(model.showAll ? "Fold every question" : "Show all questions",
                       systemImage: model.showAll ? "arrow.down.and.line.horizontal.and.arrow.up" : "arrow.up.and.line.horizontal.and.arrow.down") {
                    focus = nil
                    // Leaving every card open folds them all back into the
                    // pile, the first one too, seen from the top.
                    let folding = model.showAll
                    if folding { stop.landing = nil }
                    Motion.animate(reduceMotion, Motion.open) {
                        model.showAll.toggle()
                        model.noneOpen = folding
                        model.collapsedInAll = []
                        if folding { scrollPosition.scrollTo(edge: .top) }
                    }
                }
                .accessibilityIdentifier("toggle-view")
                .tint(palette.accent)

                if let menu { menu.tint(palette.accent) }
            }
        } else if let menu {
            ToolbarItem(placement: .topBarTrailing) { menu.tint(palette.accent) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            PageSkeleton()
        case .future:
            EmptyPage(title: "This day hasn't arrived yet.")
        case .missing:
            EmptyPage(title: "You didn't write on this day.", message: "You can still start a page for it now.",
                      action: "Start a page") { Task { await model.start() } }
        case .failed(let message):
            EmptyPage(title: "This page didn't load.", message: message, action: "Try again") { Task { await model.load() } }
        case .ready:
            DayCards(model: model, focus: $focus, open: open, collapse: collapse)
        }
    }

    /// Opens a card in place and glides it to the top in the same motion:
    /// where the card will land is worked out from the new layout up front,
    /// so the page's scroll and the cards' change of shape are one animation,
    /// and nothing else moves the page.
    ///
    /// The keyboard must never scroll the page on its own: a focused field
    /// makes iOS scroll its cursor into view, which, for a card that already
    /// has writing, is the end of the text, far below the card's top. So the
    /// cursor only goes in by itself on an empty card (its cursor sits at the
    /// top, already in view), and only once the card has landed. On a card
    /// with writing you tap where you want to carry on.
    private func open(_ key: CardKey) {
        let field = target(for: key)
        let autofocus = isEmpty(field)
        focus = nil
        if model.showAll {
            // Every card is open but this one: it unfolds where it is.
            Motion.animate(reduceMotion, Motion.open) {
                model.collapsedInAll.remove(key)
            } completion: {
                if autofocus { focusSoon(field) }
            }
            return
        }
        let to = landingOffset(for: key)
        // Tell the scroll stop before the glide asks it where it may go.
        stop.landing = to ?? .greatestFiniteMagnitude
        Motion.animate(reduceMotion, Motion.open) {
            model.active = key
            model.noneOpen = false
            if let to {
                scrollPosition.scrollTo(y: to)
            } else {
                scrollPosition.scrollTo(id: key, anchor: .top)
            }
        } completion: {
            guard autofocus, model.active == key, !model.noneOpen else { return }
            focusSoon(field)
        }
    }

    private func focusSoon(_ field: DayFocus) {
        Task {
            // A focus request made before the field exists (or while it's
            // still settling) is dropped, even though `focus` reads back as
            // set, so keep asking until a field really has the cursor.
            // (A card just made on the device can take a moment longer.)
            for attempt in 0..<50 {
                focus = field
                try? await Task.sleep(for: .milliseconds(60))
                guard focus == field || focus == nil else { return }
                if focus == field, UIResponder.current is UIKeyInput { return }
                if attempt < 49 { focus = nil }
            }
        }
    }

    /// Folds an open card back to its one line (its question was tapped).
    /// One at a time, the whole page becomes a single pile, seen from the top.
    private func collapse(_ key: CardKey) {
        focus = nil
        Motion.animate(reduceMotion, Motion.open) {
            if model.showAll {
                model.collapsedInAll.insert(key)
            } else {
                model.noneOpen = true
                stop.landing = nil
                scrollPosition.scrollTo(edge: .top)
            }
        }
    }

    private func text(_ field: DayFocus) -> String {
        switch field {
        case .response(let id): model.response(id)
        case .body(let id): model.body(id)
        case .notes: model.notes
        }
    }

    private var focusedText: String? { focus.map(text) }

    /// Room below the last card, so an opened card can glide up to the top
    /// even on a short page (without it the glide stops short and the
    /// keyboard finishes the job with a second scroll). It's always there,
    /// even with every card folded: added with the glide, the page has
    /// nowhere to go and doesn't move. It's never somewhere to scroll into:
    /// `StopAtLastCard` ends every scroll before it.
    private var bottomRoom: CGFloat {
        model.showAll ? 140 : max(140, viewportHeight - 120)
    }

    /// Where the open card sits at the top of the page, when one is open:
    /// a scroll ends there or at the last card, never in the room below.
    private var openLanding: CGFloat? {
        guard model.state == .ready, !model.showAll, !model.noneOpen, !model.keys.isEmpty else { return nil }
        return landingOffset(for: model.openKey)
    }

    private func isEmpty(_ field: DayFocus) -> Bool {
        text(field).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Where the page should scroll so `key`'s card, once open, sits just
    /// under the toolbar: below the date, every card above it is a one-line
    /// strip in its pile, and the pile ends with a 20pt gap.
    private func landingOffset(for key: CardKey) -> CGFloat? {
        guard !model.showAll, let top = model.cardsTop, let index = model.keys.firstIndex(of: key) else { return nil }
        let strip = model.stackedRowHeight + 36
        let above = index == 0 ? 0 : CGFloat(index) * strip + 20
        return max(0, top + above - 14)
    }

    private func target(for key: CardKey) -> DayFocus {
        switch key {
        case .notes: return .notes
        case .prompt(let id):
            let prompt = model.prompts.first { $0.id == id }
            if prompt?.isYourOwn == true && model.body(id).trimmingCharacters(in: .whitespaces).isEmpty { return .body(id) }
            return .response(id)
        }
    }

    private func addQuestion() async {
        guard let key = await model.addQuestion() else { return }
        // It's made on the device at once; let its card reach the page
        // before it opens and takes the cursor.
        try? await Task.sleep(for: .milliseconds(150))
        open(key)
    }
}

enum CardMode { case open, stacked, all }

/// The room below the cards is there so an opened card can glide up to the
/// top (see `bottomRoom`), not to be scrolled into: a fling or drag that
/// would end in it ends with the open card at the top, or with the last card
/// at the bottom of the screen if that's further down.
private final class ScrollStop {
    var landing: CGFloat?
}

private struct StopAtLastCard: ScrollTargetBehavior {
    let room: CGFloat
    let stop: ScrollStop
    let insets: EdgeInsets

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // In content offsets, where the top of the page is -insets.top
        // (the landing is one already, as `scrollTo(y:)` takes).
        let lastCard = context.contentSize.height - room - context.containerSize.height + insets.bottom
        var limit = lastCard
        if let landing = stop.landing { limit = max(limit, landing) }
        limit = max(limit, -insets.top)
        if target.rect.minY > limit + 1 { target.rect.origin.y = limit }
    }
}

/// The cards, in their order. All stay alive under one parent, so switching
/// modes never drops what's being typed.
private struct DayCards: View {
    /// How much of a tucked card slides under the next one.
    static let tuck: CGFloat = 50
    /// The page's coordinate space, for measuring where the cards start.
    static let page = DayPage.space

    @Bindable var model: DayModel
    var focus: FocusState<DayFocus?>.Binding
    let open: (CardKey) -> Void
    let collapse: (CardKey) -> Void

    var body: some View {
        let keys = model.keys
        let openKey: CardKey? = model.noneOpen ? nil : model.openKey
        let openIndex = openKey.flatMap { keys.firstIndex(of: $0) } ?? -1

        VStack(spacing: model.showAll ? 16 : 0) {
            ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                let mode: CardMode = model.showAll
                    ? (model.collapsedInAll.contains(key) ? .stacked : .all)
                    : (key == openKey ? .open : .stacked)
                // The last card of each pile shows in full; the others tuck
                // under the next card, showing their first line. With every
                // card open, a folded one stands on its own.
                let endsPile = mode == .stacked && (model.showAll || index == openIndex - 1 || index == keys.count - 1)
                DayCard(model: model, key: key, mode: mode, endsPile: endsPile, focus: focus) { open(key) }
                    .environment(\.collapseCard, mode == .stacked ? nil : { collapse(key) })
                    .padding(.bottom, bottomSpacing(mode: mode, endsPile: endsPile, isLast: index == keys.count - 1))
                    // Later cards lie over earlier ones in a pile.
                    .zIndex(Double(index))
                    .id(key)
            }
        }
        .scrollTargetLayout()
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.page)).minY } action: { model.cardsTop = $0 }
        // Cards reach halfway into the page gutter: they carry their own padding.
        .padding(.horizontal, -10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-page")
    }

    private func bottomSpacing(mode: CardMode, endsPile: Bool, isLast: Bool) -> CGFloat {
        if model.showAll { return 0 }
        return switch mode {
        case .all: 0
        case .open: isLast ? 0 : 20
        case .stacked: endsPile ? (isLast ? 0 : 20) : -Self.tuck
        }
    }
}

/// One card, the same view whether it's tucked in a pile or open, so opening
/// it is a single smooth change of shape: the surface grows while its
/// contents fade from the one-line label to the question and writing area.
private struct DayCard: View {
    @Environment(\.dayPalette) private var palette
    @Environment(SaveCenter.self) private var saves
    @Bindable var model: DayModel
    let key: CardKey
    let mode: CardMode
    let endsPile: Bool
    var focus: FocusState<DayFocus?>.Binding
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizonFlights) private var flights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stacked: Bool { mode == .stacked }
    private var prompt: EntryPrompt? {
        guard case .prompt(let id) = key else { return nil }
        return model.prompts.first { $0.id == id }
    }
    private var radius: CGFloat { stacked ? 22 : 26 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if stacked {
                // The same 18pt above and below the line on every card; a
                // tucked card carries extra height below that the next card
                // covers, so its visible strip matches the last card's.
                StackedRow(label: label, answered: model.isAnswered(key), prompt: prompt)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.stackedRowHeight = $0 }
                    .padding(.horizontal, 22)
                    .padding(.top, 18)
                    .padding(.bottom, 18 + (endsPile ? 0 : DayCards.tuck))
                    .transition(.opacity.animation(.easeOut(duration: 0.15)))
                    .accessibilityIdentifier("stacked-\(key)")
                    .accessibilityAction { open() }
            } else {
                Group {
                    if let prompt {
                        PromptCardContent(model: model, prompt: prompt, mode: mode, focus: focus)
                    } else {
                        NotesCardContent(model: model, mode: mode, focus: focus)
                    }
                }
                // No circle on an open card, so the question and the answer
                // share one edge.
                .padding(.horizontal, 22)
                .padding(.top, mode == .open ? 24 : 22)
                .padding(.bottom, mode == .open ? 24 : 20)
                .transition(.opacity.animation(.easeIn(duration: 0.22).delay(0.08)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(palette.surface, in: .rect(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(palette.line.opacity(stacked ? 0.7 : 0), lineWidth: 1)
        }
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(scheme == .dark ? 0.25 : (stacked ? 0.05 : 0.06)),
                radius: stacked ? 9 : 16, y: stacked ? -6 : 10)
        .contentShape(.rect(cornerRadius: radius))
        .onTapGesture { if stacked { open() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(stacked ? "" : cardIdentifier)
        .onChange(of: mode) { old, new in
            // Folding a question (or opening another) makes its answer count.
            guard case .prompt(let id) = key, old != .stacked, new == .stacked else { return }
            flights?.finishPrompt(id, model: model, reduceMotion: reduceMotion, delay: 0.45)
        }
    }

    private var cardIdentifier: String {
        switch key {
        case .prompt(let id): "prompt-card-\(id)"
        case .notes: "notes-card"
        }
    }

    private var label: String {
        if let prompt { return PromptCardContent.stackedLabel(prompt, body: model.body(prompt.id), offline: saves.offline) }
        return NotesCardContent.question
    }
}

/// A tucked card's one line, after a small circle. A question's becomes
/// that part of the day's mark once the answer counts; the notes card's
/// (not on the line) just fills once something's written.
private struct StackedRow: View {
    @Environment(\.dayPalette) private var palette
    let label: String
    let answered: Bool
    let prompt: EntryPrompt?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Group {
                if let prompt {
                    QuestionCircle(id: prompt.id, done: prompt.done, written: answered)
                } else {
                    Circle()
                        .strokeBorder(answered ? Color.clear : palette.faint, lineWidth: 1.5)
                        .background(Circle().fill(answered ? palette.accent : Color.clear))
                        .frame(width: 9, height: 9)
                }
            }
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            Text(label)
                .font(.serif(17))
                .foregroundStyle(palette.soft)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(prompt?.done == true ? "Done" : answered ? "Answered" : "Not answered yet")
        .accessibilityHint("Opens this question")
        .accessibilityAddTraits(.isButton)
    }
}

struct PromptCardContent: View {
    @Environment(\.dayPalette) private var palette
    @Bindable var model: DayModel
    let prompt: EntryPrompt
    let mode: CardMode
    @Environment(SaveCenter.self) private var saves
    var focus: FocusState<DayFocus?>.Binding
    @State private var confirmingRemove = false
    /// Its message is open in a sheet.
    @State private var reading = false
    @Environment(\.horizonFlights) private var flights

    /// Seconds without typing before an answer with a few words counts.
    static let pauseSeconds: Double = 30

    /// Has a few words, isn't done yet: a pause will make it count.
    private var waiting: Bool { !prompt.done && model.hasEnoughWords(prompt.id) }

    static func stackedLabel(_ prompt: EntryPrompt, body: String, offline: Bool = false) -> String {
        if prompt.waitingForChatGPT { return "ChatGPT hasn't written this one yet." }
        switch prompt.status {
        case .pending: return offline ? "Your fresh question comes when you're back online." : "Finding a question for you…"
        case .failed: return "No question came through this time."
        case .ready:
            let text = prompt.isYourOwn ? body : prompt.body
            return text.isEmpty ? "Your own question" : text
        }
    }

    private var questionSize: CGFloat { 23 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let note {
                note
                    .font(.system(size: 13))
                    .padding(.bottom, 8)
            }
            HStack(alignment: .top, spacing: 8) {
                question
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Your own question's text is editable, so tapping it
                    // edits rather than folds the card.
                    .collapsesCard(!prompt.isYourOwn || prompt.status != .ready)
                options
            }
            if let message {
                Button { reading = true } label: {
                    Label("Read more", systemImage: "doc.text")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.accent)
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .padding(.bottom, -6)
                .accessibilityIdentifier("prompt-read-\(prompt.id)")
                .sheet(isPresented: $reading) {
                    ReadingSheet(title: prompt.body, text: message, idPrefix: "prompt", titleFont: .serif(20)) { reading = false }
                        .environment(\.dayPalette, palette)
                }
            }
            if prompt.status == .ready {
                TextField("Write whatever comes…", text: Binding(get: { model.response(prompt.id) }, set: { model.setResponse(prompt.id, $0) }), axis: .vertical)
                    .font(.writing)
                    .lineSpacing(6)
                    .foregroundStyle(palette.ink)
                    .lineLimit((mode == .open ? 7 : 2)...)
                    .focused(focus, equals: .response(prompt.id))
                    .accessibilityLabel("Response to: \(prompt.body.isEmpty ? "your question" : prompt.body)")
                    .accessibilityIdentifier("response-\(prompt.id)")
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Every keystroke starts the pause again; once it runs out, the
        // answer counts and its mark lands on the line (an open card has no
        // circle to send it from).
        .task(id: model.response(prompt.id)) { await countPause() }
        .confirmationDialog("Remove this question and what you wrote?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(removeLabel, role: .destructive) { Task { await model.remove(prompt) } }
        }
    }

    /// More to read about the question, when it has some.
    private var message: String? {
        guard prompt.status == .ready, let message = prompt.message,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return message
    }

    private var note: Text? {
        switch prompt.kind {
        case .random, .custom where !prompt.isYourOwn:
            Text("\(Image(systemName: "sparkle"))  \(prompt.source == "chatgpt" ? "Written for you by ChatGPT" : "Written for you today")")
                .foregroundStyle(Color.dusk)
        case .custom:
            Text("Your question").foregroundStyle(palette.soft)
        case .fixed:
            nil
        }
    }

    @ViewBuilder
    private var question: some View {
        if prompt.waitingForChatGPT {
            VStack(alignment: .leading, spacing: 8) {
                Text("ChatGPT hasn't written this one yet.").font(.serif(18)).foregroundStyle(palette.soft)
                Text("It will appear here when it does.").font(.system(size: 14)).foregroundStyle(palette.soft)
            }
            .accessibilityIdentifier("prompt-waiting")
        } else if prompt.status == .pending && saves.offline {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your fresh question comes when you're back online.").font(.serif(18)).foregroundStyle(palette.soft)
                Text("You can write in the other cards meanwhile.").font(.system(size: 14)).foregroundStyle(palette.soft)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("prompt-offline")
        } else if prompt.status == .pending {
            VStack(alignment: .leading, spacing: 12) {
                ShimmerLine(widthFraction: 0.92)
                ShimmerLine(widthFraction: 0.64)
                Text("Finding a question for you…").font(.system(size: 14)).foregroundStyle(palette.soft)
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("prompt-pending")
        } else if prompt.status == .failed {
            VStack(alignment: .leading, spacing: 6) {
                Text("No question came through this time.").font(.serif(18)).foregroundStyle(palette.soft)
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.regenerate(prompt) } }
                    .font(.system(size: 15))
                    .tint(palette.accent)
            }
        } else if prompt.isYourOwn {
            TextField("What would you like to reflect on?", text: Binding(get: { model.body(prompt.id) }, set: { model.setBody(prompt.id, $0) }), axis: .vertical)
                .font(.serif(questionSize))
                .foregroundStyle(palette.soft)
                .lineLimit(1...)
                .focused(focus, equals: .body(prompt.id))
                .accessibilityLabel("Your question")
                .accessibilityIdentifier("prompt-body-\(prompt.id)")
        } else {
            Text(prompt.body)
                .font(.serif(questionSize))
                .foregroundStyle(palette.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("question-\(prompt.id)")
        }
    }

    private var options: some View {
        Menu {
            if prompt.waitingForChatGPT {
                Button("Don't wait, write one now", systemImage: "sparkle") { Task { await model.regenerate(prompt) } }
            } else if prompt.kind == .random && prompt.status != .pending {
                Button("Ask for a different question", systemImage: "arrow.clockwise") { Task { await model.regenerate(prompt) } }
            }
            // A question from Settings can be paused from today's page.
            if model.isToday, prompt.templateId != nil {
                Menu("Pause for a few days", systemImage: "pause") {
                    Section(model.isAnswered(.prompt(prompt.id)) ? "What you wrote today stays." : "You can resume it any time in Settings.") {
                        ForEach(Self.pauseChoices, id: \.days) { choice in
                            Button(choice.label) { Task { await model.pause(prompt, days: choice.days) } }
                                .accessibilityIdentifier("pause-for-\(choice.days)")
                        }
                    }
                }
                .accessibilityIdentifier("pause-prompt-\(prompt.id)")
            }
            Button(removeLabel, systemImage: "trash", role: .destructive) {
                if model.isAnswered(.prompt(prompt.id)) {
                    confirmingRemove = true
                } else {
                    Task { await model.remove(prompt) }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.soft.opacity(0.8))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .padding(.top, -10)
        .padding(.trailing, -12)
        .accessibilityLabel("Question options")
        .accessibilityIdentifier("prompt-options-\(prompt.id)")
    }

    /// How long a question can be paused for from its card (Settings can
    /// set any number of days).
    static let pauseChoices: [(label: String, days: Int)] = [
        ("For 1 day", 1), ("For 3 days", 3), ("For a week", 7), ("For two weeks", 14), ("For a month", 30),
    ]

    private var removeLabel: String { model.isToday ? "Remove from today's page" : "Remove from this page" }

    private func countPause() async {
        guard waiting else { return }
        try? await Task.sleep(for: .seconds(Self.pauseSeconds))
        guard !Task.isCancelled else { return }
        flights?.finishPrompt(prompt.id, model: model, reduceMotion: true)
    }
}

struct NotesCardContent: View {
    @Environment(\.dayPalette) private var palette
    static let question = "Anything else on your mind?"

    @Bindable var model: DayModel
    let mode: CardMode
    var focus: FocusState<DayFocus?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Self.question)
                .font(.serif(23))
                .foregroundStyle(palette.soft)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .collapsesCard()
                .accessibilityIdentifier("notes-question")
            TextField("Write freely…", text: Binding(get: { model.notes }, set: { model.setNotes($0) }), axis: .vertical)
                .font(.writing)
                .lineSpacing(6)
                .foregroundStyle(palette.ink)
                .lineLimit((mode == .open ? 7 : 2)...)
                .focused(focus, equals: .notes)
                .accessibilityLabel("General thoughts")
                .accessibilityIdentifier("notes")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A quiet placeholder line that slowly brightens and dims.
struct ShimmerLine: View {
    @Environment(\.dayPalette) private var palette
    var widthFraction: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(palette.line)
                .frame(width: geo.size.width * widthFraction)
                .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.45]) { view, phase in view.opacity(phase) } animation: { _ in .easeInOut(duration: 1.2) }
        }
        .frame(height: 14)
    }
}

struct PageSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 16) {
                    ShimmerLine(widthFraction: 0.75)
                    ShimmerLine(widthFraction: 1).opacity(0.6)
                    ShimmerLine(widthFraction: 0.82).opacity(0.6)
                }
            }
        }
        .padding(.top, 12)
        .accessibilityLabel("Loading")
    }
}

/// An empty or error state: what happened, and what to do.
struct EmptyPage: View {
    @Environment(\.dayPalette) private var palette
    let title: String
    var message: String?
    var action: String?
    var perform: () -> Void = {}

    init(title: String, message: String? = nil, action: String? = nil, perform: @escaping () -> Void = {}) {
        self.title = title
        self.message = message
        self.action = action
        self.perform = perform
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.serif(22, weight: .light)).foregroundStyle(palette.ink)
            if let message { Text(message).font(.system(size: 15)).foregroundStyle(palette.soft) }
            if let action {
                Button(action, action: perform)
                    .buttonStyle(.glassProminent)
                    .tint(palette.accent)
                    .controlSize(.large)
                    .padding(.top, 22)
            }
        }
        .padding(.top, 30)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension EnvironmentValues {
    /// Folds the card this view sits in back to its one line; nil when the
    /// card isn't open.
    @Entry var collapseCard: (() -> Void)? = nil
}

private struct CollapsesCard: ViewModifier {
    let enabled: Bool
    @Environment(\.collapseCard) private var collapseCard

    func body(content: Content) -> some View {
        if enabled, let collapseCard {
            content
                .contentShape(.rect)
                .onTapGesture(perform: collapseCard)
                .accessibilityAction(named: "Close this question", collapseCard)
        } else {
            content
        }
    }
}

extension View {
    /// Tapping an open card's question folds the card back to its one line.
    func collapsesCard(_ enabled: Bool = true) -> some View { modifier(CollapsesCard(enabled: enabled)) }
}
