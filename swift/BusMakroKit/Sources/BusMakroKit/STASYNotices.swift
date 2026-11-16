import Foundation

/// The metro and tram's notices: STASY's "news & announcements" page (stasy.gr; it has no feed, and
/// its WordPress API needs a login). The page lists the latest posts, newest first, each a link and
/// a title; their dates are in the titles ("Τρίτη 17 Νοεμβρίου"), so only the service ones that name
/// a day from today on are kept: station closures, strikes, changes to the service.
public enum STASYNotices {
    static let page = "https://www.stasy.gr/%ce%bd%ce%ad%ce%b1-%ce%b1%ce%bd%ce%b1%ce%ba%ce%bf%ce%b9%ce%bd%cf%8e%cf%83%ce%b5%ce%b9%cf%82/"
    static let serviceRx = Alerts.rx(#"κλειστ|κλείν|διακοπ|στάσ\w* εργασίας|απεργ|λειτουργ|δρομολ|εκτροπ|έργα|ωράρι|συρμ|σταθμ"#)

    /// The posts on the page, newest first: (link, title).
    static func items(_ html: String) -> [(link: String, title: String)] {
        let rx = try? NSRegularExpression(pattern: #"<a href="([^"]+)" class="gem-slider-blog-link"></a>.*?<span class="light">(.*?)</span>"#,
                                          options: [.caseInsensitive, .dotMatchesLineSeparators])
        return rx?.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(30).compactMap { m in
            guard let l = Range(m.range(at: 1), in: html), let t = Range(m.range(at: 2), in: html) else { return nil }
            let title = OSETHNotices.unescape(String(html[t]).replacingOccurrences(of: "&#8211;", with: "–").replacingOccurrences(of: "&#8230;", with: "…"))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            return (String(html[l]), title)
        } ?? []
    }

    /// The service notices among a page's posts that name a day from today to a month ahead.
    static func notices(in html: String, now: Date) -> [ServiceAlert] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let today = cal.startOfDay(for: now), ahead = today.addingTimeInterval(31 * 86_400)
        return items(html).compactMap { it in
            let r = NSRange(it.title.startIndex..., in: it.title)
            guard serviceRx.firstMatch(in: it.title, range: r) != nil else { return nil }
            let days = Alerts.dates(in: it.title, posted: now)
            guard let last = days.max(), last >= today, let first = days.min(), first <= ahead else { return nil }
            let strike = Alerts.strikeRx.firstMatch(in: it.title, range: r) != nil
            // dated the day it's about, so the calendar and the newest-first list put it where it belongs
            return ServiceAlert(title: it.title, link: it.link, date: first, lines: [], strike: strike, source: "stasy")
        }
    }

    public static func fetch(now: Date = Date()) async -> [ServiceAlert] {
        var req = URLRequest(url: URL(string: page)!, timeoutInterval: 15)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return notices(in: String(decoding: data, as: UTF8.self), now: now)
    }
}
