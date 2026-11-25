#if SparkleSupport
import AppKit
import Sparkle

#if canImport(Tiptoe)
import Tiptoe
#endif

// Keeping Sparkle's scheduled update alerts off screen.
//
// Automatic downloads do not make Sparkle silent. Its documentation lists the
// cases where a background check shows the "update available" alert instead
// of downloading: installing needs an administrator's password (the app is
// not writable by this account), the update is critical or informational,
// the Mac's version is below the item's minimumAutoupdateVersion, or the app
// has not quit for SUScheduledImpatientCheckInterval (a week by default, and
// a menu-bar app rarely quits). Each is an alert out of nowhere from a package
// whose promise is to update without a word; a person on 24 Nov 2026 rated
// WheelClick one star for "update popups".
//
// So the adapter decides instead (AlertPolicy): an update Tiptoe is holding
// installs by itself and is never shown; a critical one is Sparkle's to show;
// one that needs the person (a password, an informational or a major update)
// is put in front of them once per version, at a quiet moment by the same
// ladder a silent install waits for, so its window is there when they come
// back rather than in the middle of their work. Meanwhile, and afterwards,
// it waits for the host to show it, the same way everything else visible is
// the host's, so it is never left where nobody can find it.

extension TiptoeSparkle {
    /// Called when Sparkle has an update it would have announced in an alert
    /// of its own and was held back, with its version, and with nil once the person has looked
    /// at it or Sparkle's session ended. For a host's quiet indicator (a menu
    /// row, a dot), whose click should call ``showWaitingUpdate()``.
    ///
    /// Checks a person starts with ``checkForUpdates()`` are never held:
    /// Sparkle always shows those.
    @discardableResult
    public func onUpdateWaiting(_ handler: @escaping @MainActor (String?) -> Void) -> Self {
        onUpdateWaiting = handler
        return self
    }

    /// Called when Sparkle's update window comes up without anyone asking:
    /// a critical update, or one that needs the person, at its quiet moment.
    /// For a host that counts what interrupts the person; it shows nothing.
    @discardableResult
    public func onUpdateShown(_ handler: @escaping @MainActor (String) -> Void) -> Self {
        onUpdateShownUnasked = handler
        return self
    }

    /// The version Sparkle wanted to show and was not allowed to, or nil.
    public var waitingForPerson: String? { updateWaitingForPerson }

    /// Brings the waiting update to the front, in Sparkle's own window: a
    /// check somebody asked for, so the window, the release notes and the
    /// Install button are the point.
    public func showWaitingUpdate() {
        checkForUpdates()
    }

    func updateWaits(_ version: String?) {
        guard updateWaitingForPerson != version else { return }
        updateWaitingForPerson = version
        onUpdateWaiting?(version)
    }
}
#endif
