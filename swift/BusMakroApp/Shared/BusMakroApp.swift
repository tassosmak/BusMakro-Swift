import BusMakroKit
import SwiftUI
import TipKit

/// The app's entry point. Before anything loads it picks the city (Athens, or an experiment behind a
/// flag); then it shows ContentView, which owns the Model. Leaving for the background schedules the
/// background check for new notices, which iOS runs a few times a day.
@main
struct BusMakroApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate  // home screen quick actions
    #endif

    init() {
        #if DEBUG
        BadNetwork.install()  // the Debug menu's bad-network simulator (off unless chosen there)
        #endif
        // first, before anything loads: which city's buses (an experiment, Debug only)
        CityBus.slug = UserDefaults.standard.string(forKey: "citybusCity") ?? "patra"
        City.current = CitySwitch.chosen  // Athens, or the city you chose (Settings) or were in at the first launch
        City.shared = City.current  // and for the widgets
        Movement.feedGliding = Flags.on(.feedGliding)
        CloudSync.shared.start()  // favourites on all your devices (iCloud)
        #if os(iOS)
        if Flags.on(.appleWatch) { WatchSync.shared.start() }  // and straight to your Apple Watch
        #endif
        if Flags.on(.tips) { try? Tips.configure([.displayFrequency(.immediate)]) }
        RatingPrompt.noteUse()
        Diagnostics.shared.start()
        LiveBus.endLeftovers()
        TripLive.endLeftovers()
    }

    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .id(CitySwitch.shared.city)  // another city: the whole screen (and its Model) anew for it
                // the accessibility audit (UI tests): no animations, so it never measures a row mid-fade
                .transaction { if Style.auditSolid { $0.disablesAnimations = true } }
        }  // follows Text Size all the way, Accessibility sizes included (the map's buttons cap their own)
            .onChange(of: phase) { _, p in
                if p == .background { AlertNotices.schedule(); NetworkDownload.schedule() }
                // back in the app: new notices since (it only checked at launch and a few times a day)
                // (the screen's model does it: ContentView, so the list in the app updates too)
            }
            .backgroundTask(.appRefresh(AlertNotices.task)) {  // a few times a day: new notices about your lines
                await AlertNotices.background()
                AlertNotices.schedule()
            }
    }
}
