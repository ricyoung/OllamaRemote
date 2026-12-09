import UIKit

/// Controls the system idle timer so the screen does not dim and lock while
/// a response is being generated, or for as long as the app is open when the
/// user enables "Keep Screen On" (issue #20). A locked screen suspends the
/// app and drops in-flight connections to slow local servers.
@MainActor
public final class ScreenAwakeService {
    public static let shared = ScreenAwakeService()

    /// Keep the screen on for as long as the app is in the foreground.
    public var keepAwakeWhileOpen = false {
        didSet { apply() }
    }

    public private(set) var activeGenerations = 0

    public var shouldKeepAwake: Bool {
        keepAwakeWhileOpen || activeGenerations > 0
    }

    private let setIdleTimerDisabled: @MainActor (Bool) -> Void

    public init(
        setIdleTimerDisabled: @escaping @MainActor (Bool) -> Void = { disabled in
            UIApplication.shared.isIdleTimerDisabled = disabled
        }
    ) {
        self.setIdleTimerDisabled = setIdleTimerDisabled
    }

    /// Call when a response starts streaming. Balance with `endGeneration()`.
    public func beginGeneration() {
        activeGenerations += 1
        apply()
    }

    /// Call when a response finishes, fails, or is cancelled.
    public func endGeneration() {
        activeGenerations = max(0, activeGenerations - 1)
        apply()
    }

    private func apply() {
        setIdleTimerDisabled(shouldKeepAwake)
    }
}
