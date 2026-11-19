import AppIntents
import BusMakroKit
import Foundation

/// "When's my bus?" on the Watch (Siri, Shortcuts, the Action button): the next buses at the stop the
/// Smart Stack follows (the favourite you're at, else your first, else the nearest stop).
struct WatchNextBusIntent: AppIntent {
    static let title: LocalizedStringResource = "When's My Bus"
    static let description = IntentDescription("The next live buses at your favourite stop, or at the one nearest you.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let stop = ComplicationStop.current else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "Open BusMakro once so it can find your stop.")))
        }
        let lines = try await (stop.city.flatMap(City.init(rawValue:)) ?? .athens).stopLines(stop.id)
        let live = lines.filter { !$0.arrivalsMinutes.isEmpty }
            .flatMap { l in l.arrivalsMinutes.prefix(2).map { (l.line, $0) } }
            .sorted { $0.1 < $1.1 }.prefix(3)
        guard !live.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "No live buses at \(stop.title) right now.")))
        }
        let parts = live.map { $0.1 <= 1 ? String(localized: "\($0.0) now") : String(localized: "\($0.0) in \($0.1) min") }
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "\(stop.title): ") + parts.joined(separator: ", ")))
    }
}

struct WatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WatchNextBusIntent(),
                    phrases: ["When's my bus in \(.applicationName)", "Next bus in \(.applicationName)", "\(.applicationName) next bus"],
                    shortTitle: "When's My Bus", systemImageName: "bus.fill")
    }
}
