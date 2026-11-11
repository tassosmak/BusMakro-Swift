import AppIntents
import SwiftUI
import WidgetKit

/// Control Center (and Lock Screen, Action button) buttons, iOS 18 and later: one tap to your next
/// buses, home, or the trip planner.
@available(iOS 18.0, *)
struct NextBusesControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.tassosmak.busmakro.control.next") {
            ControlWidgetButton(action: OpenBusMakroIntent(.favourites)) { Label("Next Buses", systemImage: "bus.fill") }
        }
        .displayName("Next Buses")
        .description("Opens BusMakro on your favourite stops' next buses.")
    }
}

@available(iOS 18.0, *)
struct TakeMeHomeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.tassosmak.busmakro.control.home") {
            ControlWidgetButton(action: OpenBusMakroIntent(.home)) { Label("Take Me Home", systemImage: "house.fill") }
        }
        .displayName("Take Me Home")
        .description("Plans the trip from where you are to your Home.")
    }
}

@available(iOS 18.0, *)
struct PlanTripControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.tassosmak.busmakro.control.plan") {
            ControlWidgetButton(action: OpenBusMakroIntent(.plan)) { Label("Plan a Trip", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }
        }
        .displayName("Plan a Trip")
        .description("Opens BusMakro's trip planner.")
    }
}
