import AppIntents

/// The Live Activity's "Stop" button: ends the alert (or the following) of that bus without opening
/// the app. A LiveActivityIntent runs in the app's process, where the watch lives.
struct StopBusAlertIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Bus Alert"
    static let isDiscoverable = false

    @Parameter(title: "Bus") var bus: String

    init() {}
    init(bus: String) { self.bus = bus }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        Model.live?.stopWatching(bus)
        #endif
        return .result()
    }
}
