#if SparkleSupport
import AppKit
import Sparkle
import os

// Conditional because this file is also meant to be compiled *into* a host's
// own target, source-level, by an app that cannot link the product — one that
// ships to the App Store from the same target, where linking anything Sparkle
// would be fatal, and SwiftPM cannot vary linkage per build configuration.
// Compiled that way there is no separate Tiptoe module to import, and the
// types are already in scope.
#if canImport(Tiptoe)
import Tiptoe
#endif

/// Tiptoe for a sandboxed app.
///
/// A sandboxed app cannot replace its own bundle, which rules out every
/// lightweight updater — they all say "non-sandboxed only" — and leaves the one
/// framework whose answer is an XPC service running outside the sandbox.
///
/// Sparkle would install a downloaded update the next time the app quits, which
/// for a login-item agent can be never. This adapter takes that decision over
/// and gives it to ``Tiptoe``.
@MainActor
public final class TiptoeSparkle: NSObject {
    public let tiptoe: Tiptoe
    private var controller: SPUStandardUpdaterController?
    private let log: Logger
    /// Set by ``alignChecks(_:)``; see AlignedChecks.swift. One property rather
    /// than the timer, the observer and the schedule separately, so this file
    /// stays about starting an updater and handing installs to Tiptoe.
    var alignedChecks: AlignedChecks?
    /// Set by ``onUpdateWaiting(_:)``; see QuietUpdateAlerts.swift.
    var onUpdateWaiting: (@MainActor (String?) -> Void)?
    /// Set by ``onUpdateShown(_:)``.
    var onUpdateShownUnasked: (@MainActor (String) -> Void)?
    /// The version Sparkle wanted to show and was not allowed to, while it
    /// waits for the person; see ``waitingForPerson``.
    var updateWaitingForPerson: String?

    /// For AlignedChecks, which needs to read `lastUpdateCheckDate` and
    /// `updateCheckInterval` and to ask for a background check. Deliberately
    /// not public: a host that wants the updater itself has outgrown this
    /// adapter.
    var updater: SPUUpdater? { controller?.updater }

    public init(tiptoe: Tiptoe? = nil) {
        // Not a default argument of `Tiptoe()`: evaluating one inside a
        // `@MainActor` initializer is a Swift 6 rule, and this file is also
        // compiled straight into hosts whose target is still Swift 5.
        self.tiptoe = tiptoe ?? Tiptoe()
        log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Tiptoe", category: "tiptoe")
        super.init()
    }

    @discardableResult
    public func gate(_ name: String, _ isSatisfied: @escaping @Sendable () async -> Bool) -> Self {
        tiptoe.gate(name, isSatisfied)
        return self
    }

    @discardableResult
    public func windowsAlwaysBlock() -> Self {
        tiptoe.windowsAlwaysBlock()
        return self
    }

    /// Starting the updater schedules the first background check on Sparkle's
    /// own cycle — nothing is checked at launch, so a fresh install spends its
    /// first seconds on the person rather than on a network call.
    ///
    /// This adapter is inert unless the host's Info.plist enables automatic
    /// downloads: everything here hangs on `willInstallUpdateOnQuit`, which
    /// Sparkle only calls once it has downloaded an update by itself. See the
    /// README's "Sparkle setup".
    @discardableResult
    public func start() -> Self {
        guard controller == nil else { return self }
        TiptoeRegistry.retain(self)
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        // Reported rather than corrected: Sparkle's own documentation is
        // explicit that an app must not override this at launch, because it is
        // the person's preference to make. Without it, though, nothing here
        // ever runs and the log would otherwise be empty — which is the worst
        // possible symptom for a package whose whole job is to be invisible.
        //
        // Only the developer's omission is an error: an Info.plist that never
        // enables automatic downloads. A person who switched them off in the
        // app has made the choice this comment defends, and an error line on
        // every launch of their Mac would be noise, so that case is a debug
        // line.
        if !controller.updater.automaticallyDownloadsUpdates {
            if Self.hostEnablesAutomaticDownloads(Bundle.main.infoDictionary) {
                log.debug("Automatic downloads are switched off in this app's settings, so Tiptoe stays idle until they are switched back on")
            } else {
                log.error("Sparkle is not downloading updates automatically, so Tiptoe will never be handed one: set SUAutomaticallyUpdate (and SUEnableAutomaticChecks) to true in the app's Info.plist")
            }
        }
        tiptoe.start()
        // A schedule asked for before the updater existed was stored, not
        // armed; this is where it becomes real.
        alignedChecks?.arm()
        return self
    }

    /// Whether the host's Info.plist turns automatic downloads on: the
    /// developer's half of `automaticallyDownloadsUpdates`, the person's
    /// setting being the other.
    static func hostEnablesAutomaticDownloads(_ info: [String: Any]?) -> Bool {
        (info?["SUAutomaticallyUpdate"] as? Bool) == true
    }

    public func stop() {
        tiptoe.stop()
        alignedChecks?.stop()
        alignedChecks = nil
        controller = nil
        TiptoeRegistry.release(self)
    }

    /// For a "Check for Updates…" menu row. Deliberately routed through
    /// Sparkle's own UI: a check somebody asked for is the one moment where a
    /// window, a progress bar and the release notes are the point rather than
    /// an interruption.
    public func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// False while a check is already running — what such a menu row disables
    /// itself on.
    public var canCheckForUpdates: Bool {
        controller?.updater.canCheckForUpdates ?? false
    }
}

extension TiptoeSparkle: SPUUpdaterDelegate {
    /// Returning true is a contract: Sparkle runs no further update cycles
    /// until this block is called, so it must not be dropped on the floor.
    nonisolated public func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping @Sendable () -> Void
    ) -> Bool {
        MainActor.assumeIsolated {
            tiptoe.hold(version: item.displayVersionString) {
                immediateInstallHandler()
            }
        }
        return true
    }

    nonisolated public func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        guard let error else { return }
        // "No update found" is reported as an error on a check somebody asked
        // for; Sparkle has already said so, and it is not a fault.
        guard (error as NSError).code != Int(SUError.noUpdateError.rawValue) else { return }
        MainActor.assumeIsolated {
            log.error("update check failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension TiptoeSparkle: SPUStandardUserDriverDelegate {
    /// The build last put in front of the person at a quiet moment, so a
    /// version that needs them is shown once, not at every check.
    @MainActor static var shownBuild: String? {
        get { UserDefaults.standard.string(forKey: "TiptoeSparkleShownBuild") }
        set { UserDefaults.standard.set(newValue, forKey: "TiptoeSparkleShownBuild") }
    }

    /// What lets the adapter take scheduled alerts over at all. They come up
    /// more than "rarely": Sparkle shows a scheduled update instead of
    /// downloading it when installing needs an administrator's password, when
    /// the update is critical, informational or a major upgrade, and when the
    /// app has not quit for a week. See QuietUpdateAlerts.swift.
    nonisolated public var supportsGentleScheduledUpdateReminders: Bool { true }

    /// See ``AlertPolicy``: Sparkle shows only a critical update itself.
    nonisolated public func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        let facts = Self.facts(of: update)
        return MainActor.assumeIsolated { policy(for: facts) == .sparkleShows }
    }

    /// Everything else waits for the host's indicator, and one that needs the
    /// person is put in front of them once, when the Mac is quiet.
    nonisolated public func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        let facts = Self.facts(of: update)
        let unasked = !state.userInitiated
        MainActor.assumeIsolated {
            guard !handleShowingUpdate else {
                // Sparkle's own, on a check nobody asked for: a critical one.
                if unasked { onUpdateShownUnasked?(facts.version) }
                return
            }
            updateWaits(facts.version)
            guard policy(for: facts) == .atQuietMoment else { return }
            tiptoe.showAtQuietMoment(version: facts.version) { [weak self] in
                Self.shownBuild = facts.build
                self?.onUpdateShownUnasked?(facts.version)
                self?.showWaitingUpdate()
            }
        }
    }

    private struct Facts: Sendable {
        let version: String
        let build: String
        let critical: Bool
    }

    nonisolated private static func facts(of update: SUAppcastItem) -> Facts {
        Facts(version: update.displayVersionString, build: update.versionString, critical: update.isCriticalUpdate)
    }

    private func policy(for facts: Facts) -> AlertPolicy {
        AlertPolicy.decide(
            heldByTiptoe: tiptoe.pending?.version == facts.version,
            critical: facts.critical,
            alreadyShown: Self.shownBuild == facts.build
        )
    }

    nonisolated public func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated {
            tiptoe.cancelShowing()
            updateWaits(nil)
        }
    }

    nonisolated public func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            tiptoe.cancelShowing()
            updateWaits(nil)
        }
    }
}
#endif
