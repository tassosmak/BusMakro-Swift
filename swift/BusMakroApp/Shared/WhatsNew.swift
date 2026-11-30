import SwiftUI

/// "What's New": shown once after an update (not on a fresh install, which gets the welcome),
/// in the welcome's style. Each version's highlights live here; a version without an entry shows nothing.
enum WhatsNew {
    static let seenKey = "whatsNewSeen"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    static let notes: [String: [(String, LocalizedStringKey, LocalizedStringKey)]] = [
        "1.3": [
            ("wifi.slash", "Works without a signal", "Every stop in Athens shows its timetable, even underground or offline."),
            ("antenna.radiowaves.left.and.right", "Smooth on a weak signal", "Nearby stops appear at once, live times come first, and buses stay on the map."),
            ("battery.100percent", "Easier on your battery", "Following a bus or leaving an alert on now takes a fraction of the work."),
            ("clock.badge.checkmark", "Times you can trust", "Saved times say how old they are, Sunday shows Sunday's timetable, and no more false \"No more buses today\"."),
            ("wand.and.stars", "A calmer look", "Quieter tabs, a slim strip when you fold a stop away, and pull down to refresh."),
            ("point.topleft.down.to.point.bottomright.curvepath.fill", "Better trips", "The metro and tram are back in the planner, with smarter changes and the latest metro timetable."),
            ("checkmark.seal.fill", "Lots of fixes", "Your tracked bus stays followed from a notification or Live Activity, lines with rare routes work, and much more."),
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
