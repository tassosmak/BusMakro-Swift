import AppIntents

/// The Live Activity's "Next bus": you'll miss this one, so the alert moves to the next bus of the
/// line coming to the same stop (the "then N min" one), without opening the app. A LiveActivityIntent
/// runs in the app's process, where the watch lives.
struct NextBusAlertIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Alert for the Next Bus"
    static let isDiscoverable = false

    @Parameter(title: "Bus") var bus: String

    init() {}
    init(bus: String) { self.bus = bus }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        Model.live?.moveWatchToNextBus(bus)
        #endif
        return .result()
    }
}
