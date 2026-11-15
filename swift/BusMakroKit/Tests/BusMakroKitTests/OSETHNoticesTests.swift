import Foundation
import Testing
@testable import BusMakroKit

/// OSETH's announcements page, as it is (Drupal teasers): date, title, link.
struct OSETHNoticesTests {
    static func teaser(_ day: String, _ month: String, _ href: String, _ title: String) -> String {
        """
        <article class="main-container announcement-teaser"> <div class="release-date"> <span class="release-day"> \(day) </span> \(month) </div>
        <div class="header-body-announcement-teaser"> <h2 class="title-label"> <a href="\(href)" rel="bookmark"><span class="field field--name-title">\(title)</span> </a> </h2></div></article>
        """
    }
    static let page = teaser("13", "November 2026", "/en/article/temporary-modification-bus-routes-04a", "Temporary Modification of Bus Routes 04Α, 04Β, 04Ε, 36Χ, and 66")
        + teaser("07", "Νοέμβριος 2026", "/el/article/episkepsi", "Επίσκεψη του Αναπληρωτή Υπουργού Μεταφορών στον ΟΣΕΘ")
        + teaser("12", "October 2026", "/en/article/diversion-38", "Temporary Diversion of Bus Route No. 38")
    static let known: Set<String> = ["04A", "04B", "04E", "36Χ", "66", "38", "01X"]

    func at(_ d: Int, _ m: Int) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = m; c.day = d; c.hour = 18
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return cal.date(from: c)!
    }

    @Test func readsTheTeasers() {
        let items = OSETHNotices.items(Self.page)
        #expect(items.count == 3)
        #expect(items[0].link == "https://oseth.com.gr/en/article/temporary-modification-bus-routes-04a")
        #expect(items[1].date < items[0].date)  // "Νοέμβριος" read as November
    }

    @Test func linesInGreekLettersMatchLatinIDs() {
        #expect(OSETHNotices.lines(in: "Temporary Modification of Bus Routes 04Α, 04Β, 04Ε, 36Χ, and 66", known: Self.known)
                == ["04A", "04B", "04E", "36Χ", "66"])
        #expect(OSETHNotices.lines(in: "Προσωρινή τροποποίηση Λεωφορειακών Γραμμών Νο 04Α και 66", known: Self.known) == ["04A", "66"])
    }

    @Test func onlyRecentServiceNotices() {
        let n = OSETHNotices.notices(in: Self.page, known: Self.known, now: at(15, 11))
        // the minister's visit isn't about service; the 12 October diversion is over two weeks old
        #expect(n.count == 1)
        #expect(n[0].lines.contains("66"))
    }
}
