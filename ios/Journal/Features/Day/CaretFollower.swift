import UIKit

/// Keeps the words being written in view as an answer grows past the
/// keyboard. It waits until the cursor comes near the bottom of what's
/// visible, then glides the page up a good chunk at once, leaving room for
/// several more lines before it has to move again, rather than nudging the
/// page a line at a time as each line wraps.
@MainActor
enum CaretFollower {
    /// The page moves once the cursor comes within this of the visible bottom
    /// (about a line and a half, so it moves before iOS would nudge it)...
    static let margin: CGFloat = 44
    /// ...and brings the cursor back up to this far down the visible area.
    static let landing: CGFloat = 0.4

    static func follow(reduceMotion: Bool) {
        guard let input = UIResponder.current as? (UIView & UITextInput),
              let window = input.window,
              let end = input.selectedTextRange?.end,
              let page = pageScrollView(around: input) else { return }
        let caret = input.caretRect(for: end)
        guard !caret.isNull, !caret.isInfinite, caret.height > 0 else { return }
        let cursor = input.convert(caret, to: nil)

        let visible = page.convert(page.bounds, to: nil)
        let insets = page.adjustedContentInset
        let top = visible.minY + insets.top
        var bottom = visible.maxY - insets.bottom
        if let keyboard = KeyboardFrame.shared.frame(in: window) { bottom = min(bottom, keyboard.minY) }
        guard bottom - top > 120, cursor.maxY > bottom - margin else { return }

        let target = top + (bottom - top) * landing
        let furthest = max(-insets.top, page.contentSize.height + insets.bottom - page.bounds.height)
        let y = min(page.contentOffset.y + cursor.maxY - target, furthest)
        guard y > page.contentOffset.y + 1 else { return }

        let offset = CGPoint(x: page.contentOffset.x, y: y)
        if reduceMotion {
            page.setContentOffset(offset, animated: false)
        } else {
            UIView.animate(withDuration: 0.45, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
                page.contentOffset = offset
            }
        }
    }

    /// The page's scroll view: the nearest scrolling ancestor of the field
    /// (the field itself may be a text view, which is a scroll view too).
    private static func pageScrollView(around field: UIView) -> UIScrollView? {
        var view = field.superview
        while let current = view {
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled, !(scroll is UITextView) { return scroll }
            view = current.superview
        }
        return nil
    }
}

/// Where the keyboard is, kept from UIKit's notifications.
@MainActor
final class KeyboardFrame {
    static let shared = KeyboardFrame()
    private var screenFrame: CGRect?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { KeyboardFrame.shared.screenFrame = frame }
        }
    }

    func frame(in window: UIWindow) -> CGRect? {
        screenFrame.map { window.convert($0, from: window.screen.coordinateSpace) }
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// Whatever currently has the keyboard's focus.
    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(captureAsCurrent), to: nil, from: nil, for: nil)
        return found
    }

    @objc private func captureAsCurrent() { UIResponder.found = self }
}
