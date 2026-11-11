import AppIntents

/// Where a Control Center button (or the Action button) opens BusMakro.
enum BusMakroPlace: String, AppEnum {
    case favourites, nearby, home, work, plan, search

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place in BusMakro"
    static let caseDisplayRepresentations: [BusMakroPlace: DisplayRepresentation] = [
        .favourites: DisplayRepresentation(title: "Favourites", image: .init(systemName: "star.fill")),
        .nearby: DisplayRepresentation(title: "Nearby Stops", image: .init(systemName: "location.fill")),
        .home: DisplayRepresentation(title: "Take Me Home", image: .init(systemName: "house.fill")),
        .work: DisplayRepresentation(title: "Take Me to Work", image: .init(systemName: "briefcase.fill")),
        .plan: DisplayRepresentation(title: "Plan a Trip", image: .init(systemName: "arrow.triangle.turn.up.right.diamond.fill")),
        .search: DisplayRepresentation(title: "Search", image: .init(systemName: "magnifyingglass")),
    ]
}

/// Opens the app at a place. In both the app and the widget extension: the Control Center buttons
/// live in the extension, and iOS runs the intent in the app (openAppWhenRun), where it can steer.
struct OpenBusMakroIntent: AppIntent {
    static let title: LocalizedStringResource = "Open BusMakro"
    static let description = IntentDescription("Opens BusMakro at your favourites, nearby stops, a trip home or to work, or search.")
    static let openAppWhenRun = true

    @Parameter(title: "Open", default: .favourites) var place: BusMakroPlace

    init() {}
    init(_ place: BusMakroPlace) { self.place = place }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        switch place {
        case .favourites: Links.shared.pending = .favourites
        case .nearby: Links.shared.pending = .nearby
        case .home: Links.shared.pending = .home
        case .work: Links.shared.pending = .work
        case .plan: Links.shared.pending = .plan
        case .search: Links.shared.pending = .search
        }
        #endif
        return .result()
    }
}
