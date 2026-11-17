import SwiftUI

/// "What's New": shown once after an update (not on a fresh install, which gets the welcome),
/// in the welcome's style. Each version's highlights live here; a version without an entry shows nothing.
enum WhatsNew {
    static let seenKey = "whatsNewSeen"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    static let notes: [String: [(String, LocalizedStringKey, LocalizedStringKey)]] = [
        "1.2": [
            ("map.fill", "Trip map", "Your trip step by step on a map, with walking directions and which side of the street the stop is on."),
            ("location.north.line.fill", "Follow This Trip", "The trip on your Lock Screen, with a buzz before every change."),
            ("tram.fill", "A better trip planner", "Bus, metro and tram filters, fares, and saved and recent trips."),
            ("exclamationmark.triangle.fill", "Service notices", "OASA's notices on your lines, with a notification for strikes."),
            ("figure.roll", "Accessibility", "Station entrances, lifts and stop details."),
            ("wifi.slash", "Works offline", "Routes, stops and timetables without signal."),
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
                    Text("What's New in BusMakro \(WhatsNew.version)").font(.scaled(28, .bold)).multilineTextAlignment(.center)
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
