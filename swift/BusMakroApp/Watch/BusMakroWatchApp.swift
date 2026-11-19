import BusMakroKit
import SwiftUI
import WidgetKit

/// BusMakro on Apple Watch: favourite stops (from the iPhone, through iCloud) and the stops near you,
/// each with its lines and the minutes to the next bus. It talks to OASA directly, so it works with the
/// iPhone left at home (on a Watch with its own connection).
@main
struct BusMakroWatchApp: App {
    @State private var model: WatchModel

    init() {
        // the city the iPhone showed last (it says again when it changes)
        City.current = UserDefaults.standard.string(forKey: "city").flatMap(City.init(rawValue:)) ?? .athens
        _model = State(initialValue: WatchModel())
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-complicationPreview") {
                ComplicationPreview().task { model.start() }
            } else { WatchMapHome(model: model) }
            #else
            WatchMapHome(model: model)
            #endif
        }
    }
}

#if DEBUG
/// Debug only (-complicationPreview at launch): the four complication faces with live data, since putting
/// them on a watch face in the simulator takes a dozen taps.
struct ComplicationPreview: View {
    @State private var entry = NextBusEntry.sample

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack {
                    NextBusView(entry: entry, forced: .accessoryCircular)
                        .frame(width: 50, height: 50).background(.white.opacity(0.1), in: Circle())
                    NextBusView(entry: entry, forced: .accessoryCorner)
                        .frame(width: 50, height: 50)
                }
                NextBusView(entry: entry, forced: .accessoryRectangular)
                    .padding(6).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                NextBusView(entry: entry, forced: .accessoryInline)
            }
        }
        .task {  // again until the app has chosen the stop (it needs your location first)
            for _ in 0..<6 {
                if let e = await NextBusProvider.load().first { entry = e; if e.stop != nil { break } }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}
#endif
