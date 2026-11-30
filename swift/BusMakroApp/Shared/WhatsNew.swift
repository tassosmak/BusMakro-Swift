import SwiftUI

/// "What's New": shown once after an update (not on a fresh install, which gets the welcome),
/// in the welcome's style. Each version's highlights live here; a version without an entry shows nothing.
enum WhatsNew {
    static let seenKey = "whatsNewSeen"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    static let notes: [String: [(String, LocalizedStringKey, LocalizedStringKey)]] = [
        "1.3": [
            ("wifi.slash", "Timetables without internet", "Every stop in Athens shows its times offline, and you can still plan trips."),
            ("clock.badge.checkmark", "Times from OASA's own plan", "Scheduled times at every stop come from OASA's plan, and Sundays show the Sunday timetable."),
            ("figure.roll", "Accessibility and help nearby", "Wheelchair-friendly stops, Line 1 lifts, and the nearest ticket point and taxi rank in a stop's ⓘ."),
            ("battery.100percent", "Far less battery", "Following a bus or leaving a bus alert on uses a fraction of what it did."),
            ("bus.fill", "Your bus, top right", "The bus button sits top right; pull a list down to refresh."),
            ("rectangle.bottomhalf.inset.filled", "Fold a stop away", "Drag a stop or line down to a strip that keeps its next bus in view."),
            ("tram.fill", "Metro and tram in your trips", "They're back in the trip planner, with the latest timetables."),
        ],
        "1.2": [
            ("building.2.fill", "Hello, Thessaloniki", "Live buses, the metro and OSETH's notices. BusMakro picks your city for you."),
            ("bell.badge.fill", "Never miss your bus", "Get a heads-up a few stops or minutes before it arrives, even with your phone locked."),
            ("bus.fill", "Sit back, we'll wake you", "On a bus? Pick where you get off and we'll buzz you one stop before."),
            ("map.fill", "A Live Activity that shows the way", "Watch your bus come to you on the map, and know when it's time to leave."),
            ("clock.arrow.circlepath", "Your usual stop, first", "BusMakro learns your routine and shows the right stop at the right time."),
            ("figure.roll", "Step-free trips", "Routes for wheelchairs, prams and heavy bags."),
            ("tram.fill", "The Proastiakos, live", "Suburban trains moving on the map in real time."),
            ("icloud.fill", "Everywhere you are", "Favourites and trips in sync on all your devices."),
        ],
    ]

    /// Whether to show it now. A fresh install just marks this version as seen.
    static func shouldShow(onboarded: Bool) -> Bool {
        let d = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("-noWhatsNew") { return false }
        guard onboarded else { d.set(version, forKey: seenKey); return false }
        guard d.string(forKey: seenKey) != version else { return false }
        guard notes[version] != nil else { d.set(version, forKey: seenKey); return false }
        return true
    }

    static func markSeen() { UserDefaults.standard.set(version, forKey: seenKey) }
}

struct WhatsNewView: View {
    var onContinue: () -> Void

    var body: some View {
        let items = WhatsNew.notes[WhatsNew.version] ?? []
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Text("What's New in BusMakro \(WhatsNew.version)").font(.scaled(28, .semibold)).multilineTextAlignment(.center)
                        .padding(.top, 48).appearing(0)
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(items.enumerated()), id: \.offset) { i, f in
                            HStack(alignment: .top, spacing: 16) {
                                Image(systemName: f.0).font(.scaled(26)).foregroundStyle(.tint).frame(width: 40)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.1).font(.scaled(15, .semibold))
                                    Text(f.2).font(.scaled(15)).foregroundStyle(Color.quietText)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .appearing(2 + i)
                        }
                    }
                    .padding(.horizontal, 32).padding(.top, 30)
                }
            }
            Button(action: onContinue) {
                Text("Continue").font(.scaled(17, .semibold)).frame(maxWidth: .infinity).frame(minHeight: 50)
            }
            .prominentButton()
            .padding(.horizontal, 32).padding(.vertical, 24).appearing(9)
        }
        .frame(maxWidth: 520)
    }
}
