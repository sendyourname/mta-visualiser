import ActivityKit
import AppIntents
import Foundation

/// Interactive Lock Screen / Dynamic Island button: re-fetches live MTA GTFS-RT data on-device
/// and updates the Live Activity in place without opening the app.
public struct RefreshLiveActivityIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Refresh Live Train"
    public static var description = IntentDescription("Fetches the latest MTA subway ETA and updates the Live Activity in place.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Activity ID")
    public var activityId: String

    public init() {
        self.activityId = ""
    }

    public init(activityId: String) {
        self.activityId = activityId
    }

    public func perform() async throws -> some IntentResult {
        await LiveActivityManager.shared.refresh(activityId: activityId)
        return .result()
    }
}

/// Interactive Lock Screen / Dynamic Island button: ends the Live Activity immediately.
public struct EndLiveActivityIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "End Train Tracking"
    public static var description = IntentDescription("Dismisses the active MTA subway Live Activity.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Activity ID")
    public var activityId: String

    public init() {
        self.activityId = ""
    }

    public init(activityId: String) {
        self.activityId = activityId
    }

    public func perform() async throws -> some IntentResult {
        await LiveActivityManager.shared.end(activityId: activityId)
        return .result()
    }
}
