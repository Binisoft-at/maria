import Foundation
import CoreSpotlight
import MariaCore

/// What is running right now, told to the system as an `NSUserActivity`:
/// - **Handoff** – the practice or routine shows up on your other iPhone, iPad or Mac and opens there.
/// - **Siri suggestions** (iPhone) – practices and the morning routine you start at the same time of day are offered
///   on the Lock Screen and in Spotlight. Prayers and incantations go to Handoff only, never into suggestions.
///
/// Both activity types are declared in the Info.plist (`NSUserActivityTypes`) of the iPhone and the Mac app.
@MainActor
enum MariaActivity {
    nonisolated static let practiceType = activityType("practice")
    nonisolated static let routineType = activityType("routine")

    private static let idKey = "id"
    private static var current: NSUserActivity?

    /// The declared type with this suffix – the bundle id comes from the build settings, never from code.
    nonisolated private static func activityType(_ suffix: String) -> String {
        let declared = (Bundle.main.object(forInfoDictionaryKey: "NSUserActivityTypes") as? [String]) ?? []
        if let match = declared.first(where: { $0.hasSuffix("." + suffix) }) { return match }
        return AppConfig.bundleIdentifier + "." + suffix
    }

    // MARK: Telling the system

    /// A practice started (AppModel.play). One without an id (a breathing session or a timer from a sheet) ends the
    /// activity of what ran before.
    static func beginPractice(id: String, title: String) {
        guard !id.isEmpty, IntentBridge.isRealRun else {
            end()
            return
        }
        let activity = NSUserActivity(activityType: practiceType)
        activity.title = title
        activity.userInfo = [idKey: id]
        activity.requiredUserInfoKeys = [idKey]
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        #if os(iOS)
        activity.isEligibleForPrediction = true
        activity.persistentIdentifier = persistentID(practice: id)
        #endif
        become(activity)
    }

    /// The morning routine, a prayer or an incantation started (AppModel.startRoutine).
    static func beginRoutine(_ routine: Routine) {
        guard IntentBridge.isRealRun else { return }
        let isMorning = routine.id == Routine.morningID
        let activity = NSUserActivity(activityType: routineType)
        activity.title = routine.displayTitle
        activity.userInfo = [idKey: routine.id]
        activity.requiredUserInfoKeys = [idKey]
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        #if os(iOS)
        activity.isEligibleForPrediction = isMorning
        if isMorning { activity.persistentIdentifier = "routine." + routine.id }
        #endif
        become(activity)
    }

    /// The practice or routine ended – Handoff stops offering it.
    static func end() {
        current?.invalidate()
        current = nil
    }

    /// A practice was deleted: Siri stops suggesting it.
    static func forget(practiceID: String) {
        #if os(iOS)
        guard !practiceID.isEmpty else { return }
        NSUserActivity.deleteSavedUserActivities(withPersistentIdentifiers: [persistentID(practice: practiceID)]) {}
        #endif
    }

    private static func persistentID(practice id: String) -> String {
        "practice." + id
    }

    private static func become(_ activity: NSUserActivity) {
        current?.invalidate()
        current = activity
        activity.becomeCurrent()
    }

    // MARK: Continuing

    /// An activity from Handoff, a Siri suggestion or Spotlight: opens what it names (RootView's
    /// `onContinueUserActivity` for `practiceType`, `routineType` and `CSSearchableItemActionType`).
    static func handle(_ activity: NSUserActivity) {
        if activity.activityType == CSSearchableItemActionType {
            openSpotlightItem(activity)
            return
        }
        guard let id = activity.userInfo?[idKey] as? String, !id.isEmpty else { return }
        if activity.activityType == practiceType {
            IntentBridge.launch(practiceID: id)
        } else if activity.activityType == routineType {
            IntentBridge.launch(route: id == Routine.morningID ? "routine" : "routine/" + id)
        }
    }

    /// A practice tapped in Spotlight (the system normally runs `OpenPracticeIntent` – this covers the classic way
    /// in, whose identifier carries the practice id, possibly behind a type prefix).
    private static func openSpotlightItem(_ activity: NSUserActivity) {
        guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, !identifier.isEmpty else { return }
        var candidates = [identifier]
        for separator in ["/", ":", "|"] {
            if let last = identifier.components(separatedBy: separator).last, !last.isEmpty, last != identifier {
                candidates.append(last)
            }
        }
        let context = IntentBridge.context
        for candidate in candidates {
            if let practice = LibraryService.practice(externalID: candidate, in: context), !practice.isArchived {
                IntentBridge.launch(practiceID: practice.externalID)
                return
            }
        }
    }
}
