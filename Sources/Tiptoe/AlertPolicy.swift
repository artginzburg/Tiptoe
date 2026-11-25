/// What happens to an update Sparkle wants to put in front of the person on a
/// scheduled check, from plain facts so every rule runs in a test. Sparkle-free,
/// though only the Sparkle adapter asks: the adapter's own file cannot be
/// compiled without it.
///
/// Sparkle shows a scheduled update, instead of downloading it, in cases a
/// person must act on (an administrator's password, an informational or a
/// major update) and in one they need not (the app has not quit for a week,
/// so Sparkle grows impatient with an update it already downloaded). Showing
/// none at all would leave the first kind uninstalled forever on a Mac whose
/// setup already makes updating hard; showing them whenever Sparkle checks is
/// the popups this package promises not to make.
public enum AlertPolicy: Equatable {
    /// Sparkle shows it now, its own way. Only for a critical update: its
    /// publisher asked for it to be seen.
    case sparkleShows
    /// Tiptoe shows it at a quiet moment, once per version
    /// (``Tiptoe/showAtQuietMoment(version:_:)``).
    case atQuietMoment
    /// Nobody shows it: Tiptoe installs it by itself, or it was already shown
    /// once. It waits for the host's own indicator.
    case waits

    /// - Parameters:
    ///   - heldByTiptoe: the update is the one Tiptoe is already holding for a
    ///     quiet moment, so it installs without the person.
    ///   - critical: the publisher marked it critical in the feed.
    ///   - alreadyShown: this version was already put in front of the person.
    public static func decide(heldByTiptoe: Bool, critical: Bool, alreadyShown: Bool) -> AlertPolicy {
        if heldByTiptoe { return .waits }
        if critical { return .sparkleShows }
        return alreadyShown ? .waits : .atQuietMoment
    }
}
