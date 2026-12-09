import SwiftUI
import UIKit

/// The page is the only thing that scrolls. A growing `TextField` is backed
/// by a `UITextView`, which is a scroll view of its own: while it's a touch
/// shorter than its text (mid-growth, or by a rounding sliver) a drag that
/// starts on the writing scrolls the text inside its box instead of moving
/// the page. This turns off dragging on every writing area inside the page,
/// so the drag always falls through to the page.
struct PageOwnsScrolling: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) { probe.setNeedsLayout() }

    final class Probe: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isHidden = true
        }

        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            tame()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            tame()
        }

        /// Defer to the next turn so newly mounted fields are in the hierarchy.
        private func tame() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let page = self.pageScrollView else { return }
                PageOwnsScrolling.tame(in: page)
            }
        }

        private var pageScrollView: UIScrollView? {
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView, !(scroll is UITextView) { return scroll }
                view = current.superview
            }
            return nil
        }
    }

    @MainActor
    static func tame(in view: UIView) {
        if let text = view as? UITextView {
            // A text view that can't scroll lets the drag fall through to the
            // page (and is as tall as its text, which is how it's laid out anyway).
            if text.isScrollEnabled { text.isScrollEnabled = false }
            text.panGestureRecognizer.isEnabled = false
            text.bounces = false
            text.showsVerticalScrollIndicator = false
            return
        }
        for sub in view.subviews { tame(in: sub) }
    }
}
