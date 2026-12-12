import SwiftUI
import UIKit

// "Still water": the web app's palette (app/assets/tailwind/application.css),
// with its dark "night lake" set. Questions and writing are set in New York,
// Apple's serif (the native counterpart to the web's Literata); everything
// else is SF in light weights.

extension Color {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light) })
    }

    /// The page: mist by day, deep lake at night.
    static let base = dynamic(0xEDF1EF, 0x11181A)
    static let surface = dynamic(0xF7F9F8, 0x182326)
    /// The user's words.
    static let ink = dynamic(0x273739, 0xD8E2DF)
    /// Questions, secondary text.
    static let soft = dynamic(0x586B6D, 0x9AADAB)
    /// Placeholders, quiet controls.
    static let faint = dynamic(0x8D9C9D, 0x62716F)
    static let line = dynamic(0xD6DFDC, 0x253236)
    /// The one action color.
    static let sage = dynamic(0x466E66, 0x8DBCB0)
    static let sageWash = dynamic(0xDDE8E4, 0x1D2E2C)
    /// Questions written for you (AI).
    static let dusk = dynamic(0x635E9B, 0xAAA5DA)
    static let duskWash = dynamic(0xE4E2F0, 0x22213A)
    /// Removing things.
    static let rose = dynamic(0xA5534F, 0xD78F8A)
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Font {
    /// A question, or the day's title.
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// The user's writing.
    static let writing = Font.system(size: 18, weight: .regular, design: .serif)
}

/// A day card's surface: soft, lifted, never loud.
struct CardSurface: ViewModifier {
    var radius: CGFloat = 26
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(Color.surface, in: .rect(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.05), radius: 16, y: 10)
    }
}

extension View {
    func cardSurface(radius: CGFloat = 26) -> some View { modifier(CardSurface(radius: radius)) }
}

/// The app's motion: calm springs, and none at all with Reduce Motion.
enum Motion {
    static let card = Animation.spring(duration: 0.45, bounce: 0.12)
    static let gentle = Animation.easeInOut(duration: 0.35)
    /// Opening a card: the card grows and the page glides it to the top as
    /// one smooth, unbouncy motion.
    static let open = Animation.smooth(duration: 0.38)
    /// The page gliding up to keep the words being written in view.
    static let follow = Animation.smooth(duration: 0.45)

    @MainActor static func animate(_ reduceMotion: Bool, _ animation: Animation = card, _ body: () -> Void) {
        if reduceMotion {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t, body)
        } else {
            withAnimation(animation, body)
        }
    }

    /// The same, then `completion` once the motion has finished.
    @MainActor static func animate(_ reduceMotion: Bool, _ animation: Animation, _ body: () -> Void,
                                   completion: @escaping () -> Void) {
        if reduceMotion {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t, body)
            completion()
        } else {
            withAnimation(animation, completionCriteria: .logicallyComplete, body, completion: completion)
        }
    }
}

/// One calm column of writing, whatever the screen: on an iPhone the page
/// fills the width; on an unfolded iPhone Duo, an iPad or a phone on its side
/// the column stops at a comfortable line length and centres, with the sky
/// and the page colour running edge to edge. Scrolling still works anywhere
/// across the screen, margins included.
enum Column {
    static let width: CGFloat = 620

    /// The side margins that centre a column on a screen `container` points
    /// wide, always clear of the safe area at each side (the Duo's toolbar
    /// column, a phone's camera in landscape) by at least `minimum`.
    static func margins(_ container: CGFloat, insets: EdgeInsets, minimum: CGFloat = 0) -> (leading: CGFloat, trailing: CGFloat) {
        let centred = (container - width) / 2
        return (max(insets.leading + minimum, centred), max(insets.trailing + minimum, centred))
    }
}

/// A scroll view's content in one centred column, inside the safe area.
private struct ReadableColumn: ViewModifier {
    let minimum: CGFloat
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let m = Column.margins(width, insets: EdgeInsets(), minimum: minimum)
        content
            .contentMargins(.leading, m.leading, for: .scrollContent)
            .contentMargins(.trailing, m.trailing, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// A List runs under the side safe areas and keeps its content out of them
/// itself, so its rows, dividers and headers share one edge (left to the
/// safe area, a List stops its rows flush against the Duo's toolbar column
/// and draws its dividers into it). Only the side edges are ignored, so the
/// keyboard and home indicator still push the content up. The insets are
/// read by a clear background that keeps to the safe area: the list itself,
/// ignoring it, would read zero.
private struct ReadableList: ViewModifier {
    let minimum: CGFloat
    @State private var frame = Frame()

    struct Frame: Equatable {
        var width: CGFloat = 0
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
    }

    func body(content: Content) -> some View {
        let m = Column.margins(frame.width, insets: EdgeInsets(top: 0, leading: frame.leading, bottom: 0, trailing: frame.trailing), minimum: minimum)
        content
            .contentMargins(.leading, m.leading, for: .scrollContent)
            .contentMargins(.trailing, m.trailing, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .ignoresSafeArea(.container, edges: .horizontal)
            .background {
                Color.clear.onGeometryChange(for: Frame.self) {
                    Frame(width: $0.size.width, leading: $0.safeAreaInsets.leading, trailing: $0.safeAreaInsets.trailing)
                } action: { frame = $0 }
            }
    }
}

extension View {
    /// Keeps a scroll view's content in one centred column (see `Column`).
    /// `minimum` is the margin it keeps on narrow screens.
    func readableColumn(minimum: CGFloat = 0) -> some View {
        modifier(ReadableColumn(minimum: minimum))
    }

    /// The same column for a List, at least `minimum` clear of each side's
    /// safe area (see `ReadableList`).
    func readableList(minimum: CGFloat = 20) -> some View {
        modifier(ReadableList(minimum: minimum))
    }

    /// Reports whether the system keeps its status bar and toolbar in a
    /// column at one side of the screen (an unfolded iPhone Duo, either way
    /// up) rather than in a bar across the top. That column is a deep safe
    /// area on one side only; an iPhone on its side has the same inset on
    /// both, an iPad none. Read, like `ReadableList`, by a clear view that
    /// keeps to the safe area inside one that runs under the sides.
    func onSideColumnChange(_ action: @escaping (Bool) -> Void) -> some View {
        background {
            Color.clear
                .ignoresSafeArea(.container, edges: .horizontal)
                .background {
                    Color.clear.onGeometryChange(for: Bool.self) {
                        abs($0.safeAreaInsets.leading - $0.safeAreaInsets.trailing) > 24
                    } action: { action($0) }
                }
        }
    }
}
