import Foundation
import Testing
@testable import BusMakroKit

/// STASY's page as it is: a link, then the title in a span.
struct STASYNoticesTests {
    static func post(_ href: String, _ title: String) -> String {
        #"<article><a href="\#(href)" class="gem-slider-blog-link"></a> <div class="gem-slider-item-image"></div> <div class="post-title"> <h5 class="entry-title"><span class="entry-title-date"></span><span class="light">\#(title)</span></h5></div></article>"#
    }
    static let page = post("https://www.stasy.gr/a/", "Κλειστοί την Τρίτη 17 Νοεμβρίου από τις 2 το μεσημέρι οι σταθμοί του Μετρό ΣΥΝΤΑΓΜΑ, ΠΑΝΕΠΙΣΤΗΜΙΟ &#8211; οι συρμοί θα διέρχονται χωρίς στάση")
        + post("https://www.stasy.gr/b/", "ΣΤΑ.ΣΥ: Θετικά αποτελέσματα στη μάχη κατά της εισιτηριοδιαφυγής")
        + post("https://www.stasy.gr/c/", "Στάση εργασίας την Πέμπτη 2 Οκτωβρίου")

    func at(_ d: Int, _ m: Int) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = m; c.day = d; c.hour = 10
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return cal.date(from: c)!
    }

    @Test func readsThePosts() {
        let items = STASYNotices.items(Self.page)
        #expect(items.count == 3)
        #expect(items[0].title.contains("ΣΥΝΤΑΓΜΑ, ΠΑΝΕΠΙΣΤΗΜΙΟ – οι συρμοί"))
    }

    @Test func onlyServiceNoticesStillAhead() {
        let n = STASYNotices.notices(in: Self.page, now: at(16, 11))
        // the closure on the 17th; not the fare-dodging news, not October's strike
        #expect(n.count == 1)
        #expect(n[0].source == "stasy" && n[0].link == "https://www.stasy.gr/a/")
        #expect(n[0].days.contains { Calendar.current.component(.day, from: $0) == 17 })
    }
}
