import BusMakroKit
import SwiftUI
import WidgetKit

/// The next bus on the watch face: at your first favourite stop (or the nearest), the line coming soonest
/// and its minutes. watchOS refreshes a complication only a few times an hour, so each refresh asks OASA
/// once and lays out a minute-by-minute countdown until the next one.
@main
struct BusMakroComplications: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextBus", provider: NextBusProvider()) { entry in
            NextBusView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Next Bus")
        .description("The next bus at your favourite stop.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
