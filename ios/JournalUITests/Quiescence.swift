import ObjectiveC
import XCTest

/// Before and after every action XCUITest waits for the app to go idle,
/// including for its animations to finish. On the iOS 27 simulator the
/// first menu presented after launch never reports its animations done, so
/// that wait runs out its full minute, twice per menu (tapping it, then its
/// item). While `skippingAnimations` runs, XCUITest still waits for the app
/// to be idle, just not for animations; the test then waits for what it
/// needs to see (the menu's item, the screen it opens) as usual.
///
/// This replaces a private XCUITest method, so it's tolerant: if the method
/// isn't there (a different Xcode), nothing changes and tests only run slower.
enum Quiescence {
    nonisolated(unsafe) private static var skipping = false

    static func skippingAnimations(_ body: () -> Void) {
        _ = installed
        skipping = true
        defer { skipping = false }
        body()
    }

    private static let installed: Bool = {
        guard let process = NSClassFromString("XCUIApplicationProcess") else { return false }
        let twoArgs = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        if let method = class_getInstanceMethod(process, twoArgs) {
            typealias Original = @convention(c) (AnyObject, Selector, Bool, Bool) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
            let replacement: @convention(block) (AnyObject, Bool, Bool) -> Void = { this, animations, preEvent in
                original(this, twoArgs, animations && !skipping, preEvent)
            }
            method_setImplementation(method, imp_implementationWithBlock(replacement))
            return true
        }
        let oneArg = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")
        if let method = class_getInstanceMethod(process, oneArg) {
            typealias Original = @convention(c) (AnyObject, Selector, Bool) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
            let replacement: @convention(block) (AnyObject, Bool) -> Void = { this, animations in
                original(this, oneArg, animations && !skipping)
            }
            method_setImplementation(method, imp_implementationWithBlock(replacement))
            return true
        }
        return false
    }()
}
