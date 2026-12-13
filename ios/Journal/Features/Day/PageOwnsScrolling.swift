import SwiftUI
import UIKit

/// The page is the only thing that scrolls. A growing `TextField` is backed
/// by a `UITextView`, which is a scroll view of its own: while it's a touch
/// shorter than its text (mid-growth, or by a rounding sliver) a drag that
/// starts on the writing scrolls the text inside its box instead of moving
/// the page. This turns off dragging on every writing area inside the page,
/// so the drag always falls through to the page.
///
/// It also holds the page to up and down: whatever its safe areas do (the
/// unfolded Duo moves its bar between a side column and the top), the page
/// never sits or scrolls sideways.
struct PageOwnsScrolling: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) { probe.setNeedsLayout() }

    final class Probe: UIView {
        private weak var held: UIScrollView?
        private var watch: NSKeyValueObservation?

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
                self.hold(page)
            }
        }

        /// Keeps the page's sideways offset where its left inset puts it.
        private func hold(_ page: UIScrollView) {
            if held !== page {
                held = page
                page.alwaysBounceHorizontal = false
                page.showsHorizontalScrollIndicator = false
                watch = page.observe(\.contentOffset, options: [.new]) { page, _ in
                    MainActor.assumeIsolated { PageOwnsScrolling.square(page) }
                }
            }
            PageOwnsScrolling.square(page)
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
    static func square(_ page: UIScrollView) {
        let x = -page.adjustedContentInset.left
        if abs(page.contentOffset.x - x) > 0.5 {
            page.contentOffset.x = x
        }
    }

    @MainActor
    static func tame(in view: UIView) {
        if let text = view as? UITextView {
            text.panGestureRecognizer.isEnabled = false
            text.bounces = false
            text.showsVerticalScrollIndicator = false
            return
        }
        for sub in view.subviews { tame(in: sub) }
    }
}
