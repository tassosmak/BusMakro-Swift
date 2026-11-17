import SwiftUI

/// BusMakro on Apple Watch: favourite stops (from the iPhone, through iCloud) and the stops near you,
/// each with its lines and the minutes to the next bus. It talks to OASA directly, so it works with the
/// iPhone left at home (on a Watch with its own connection).
@main
struct BusMakroWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup { WatchRootView(model: model) }
    }
}
