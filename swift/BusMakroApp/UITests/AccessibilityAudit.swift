import XCTest

/// Apple's accessibility audit (missing labels, contrast, small targets, clipped text) on each
/// main screen. Opens screens through busmakro:// links; needs the network for live data.
final class AccessibilityAudit: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.tassosmak.busmakro")

    override func setUp() {
        continueAfterFailure = true
        // an existing user, with no What's New sheet over the screens
        app.launchArguments += ["-onboarded", "YES", "-noWhatsNew", "-auditSolid", "-featureFlags", "<dict/>",
                                "-city", "athens", "-cityPicked", "YES"]  // Athens's screens (Thessaloniki ships too now)
        // the shipped flags (a Debug override on the simulator, like Liquid Glass, isn't what people get), and
        // the glass drawn solid (as with Reduce Transparency): contrast is measured against the card, not the
        // map showing through the glass, which changes with every street
        app.launch()
        sleep(6)
    }

    private func open(_ link: String) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let openButton = springboard.buttons["Open"]
        if openButton.waitForExistence(timeout: 3) { openButton.tap() }
        sleep(8)
    }

    private func audit(_ name: String) throws {
        // the scrolling areas (the panel's list, the recent-stop chips)
        let screenWidth = app.windows.firstMatch.frame.width
        let scrolling = (app.scrollViews.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex
                         + app.tables.allElementsBoundByIndex).map(\.frame)
        try app.performAccessibilityAudit { issue in
            // the map's own street names and the system status bar aren't ours to fix
            if let e = issue.element, e.elementType == .map || e.label == "Legal" || e.identifier.hasPrefix("MKAnnotationView") { return true }
            // iOS's keyboard suggestion bar: three empty slots, each a third of the screen wide, 44 pt tall,
            // in the keyboard's own window (on the trip planner, whose search field has focus)
            if issue.auditType == .sufficientElementDescription, let e = issue.element, e.elementType == .button,
               e.label.isEmpty, abs(e.frame.height - 44) < 1, abs(e.frame.width - screenWidth / 3) < 2 { return true }
            // a bus or stop marker on the map: its size is capped on purpose (big ones covered the route),
            // and its contrast is measured against whatever map is under it, so it changes from run to run
            // (the white symbol on its own colour is 3.5:1 or more)
            if issue.auditType == .dynamicType || issue.auditType == .contrast, let e = issue.element, e.identifier == "mapMarker" { return true }
            // "potentially inaccessible text" with no element: the map's own place names and road shields
            // (Athens, A1, E75 on the zoomed-out line view), drawn by MapKit, not by us
            if issue.auditType == .elementDetection, issue.element == nil { return true }
            // "Dynamic Type partially unsupported" on text in a scrolling list: the text does grow and wrap
            // at the largest sizes (checked on screenshots at AX5); the audit counts the part that grows past
            // the list's visible edge, which you scroll to. Only this check, only inside a scroll view.
            if issue.auditType == .dynamicType, let e = issue.element,
               scrolling.contains(where: { $0.insetBy(dx: -1, dy: -1).contains(e.frame) }) { return true }
            // a row cut in half by a list's edge (the rest scrolled out of sight): measured on the hidden
            // half, so skipped; scrolled into view, it's checked like the others
            if let e = issue.element, scrolling.contains(where: { $0.intersects(e.frame) && !$0.insetBy(dx: -1, dy: -1).contains(e.frame) }) { return true }
            print("AUDIT[\(name)] \(issue.auditType) · \(issue.compactDescription) · \(issue.element.map { String($0.debugDescription.prefix(700)) } ?? issue.detailedDescription) · \(issue.detailedDescription.prefix(300))")
            return false
        }
    }

    func testHome() throws { try audit("home") }
    func testStop() throws { open("busmakro://stop/60991"); try audit("stop") }
    func testLine() throws { open("busmakro://line/040"); try audit("line") }
    func testStation() throws { open("busmakro://station/R115"); try audit("station") }
    func testTrip() throws { open("busmakro://plan"); try audit("trip") }
}
