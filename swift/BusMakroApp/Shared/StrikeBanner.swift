import BusMakroKit
import SwiftUI

/// Strike mode: a strike today, red, at the top of the home list; tap for the notice. The trip
/// planner leaves out what it stops (Model.strikeModes) and says so.
struct StrikeBanner: View {
    let alert: ServiceAlert
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { if let u = URL(string: alert.link) { openURL(u) } } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "xmark.octagon.fill").font(.title3).foregroundStyle(.red).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(alert.source == "stasy" ? "Metro and tram strike today" : "Bus strike today").font(.scaled(14, .semibold))
                    Text(alert.title).font(.scaled(12)).foregroundStyle(.subtle).lineLimit(3)
                    Text("Trips you plan leave it out.").font(.scaled(11, .semibold)).foregroundStyle(.red)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: Style.cardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Opens the notice"))
    }
}
