import Foundation

/// Thessaloniki's service notices: OSETH's announcements pages (oseth.com.gr, Greek and English;
/// OASTH's own RSS feed is empty). Each announcement on the page has its date, title and link; the
/// service ones (route changes, diversions, suspensions, strikes) become ServiceAlerts, with the
/// line numbers in their titles ("Bus Routes 04Α, 04Β and 66", "Γραμμών Νο 04Α…").
public enum OSETHNotices {
    static let pages = ["https://oseth.com.gr/el/nea-anakoinoseis", "https://oseth.com.gr/en/news-announcements"]
    static let base = "https://oseth.com.gr"

    /// Announcements about service, not news (projects, visits, campaigns).
    static let serviceRx = Alerts.rx(#"τροποποί|εκτροπ|διακοπ|αναστολ|προσωριν|απεργ|στάσ\w* εργασίας|δρομολογ|modif|divers|suspen|strike|work stoppage|temporar|route"#)
    static let linesRx = Alerts.rx(#"(γραμμ\w*|routes?|lines?)\s+(.*)"#)

    struct Item { let title: String, link: String, date: Date }

    /// The announcements on one page: day and "Month year" from the release date, title and link.
    static func items(_ html: String) -> [Item] {
        let day = Alerts.rx(#"release-day">\s*(\d{1,2})\s*</span>\s*([^<]+?)\s*</div>"#)
        let title = Alerts.rx(#"<h2 class="title-label">\s*<a href="([^"]+)"[^>]*>\s*<span[^>]*>(.*?)</span>"#)
        var out: [Item] = []
        for chunk in html.components(separatedBy: #"class="release-date""#).dropFirst() {
            let c = #"class="release-date""# + chunk
            guard let d = Alerts.groups(day, c).first, let t = Alerts.groups(title, c).first,
                  let dd = d[1].flatMap({ Int($0) }), let my = d[2], let href = t[1], let raw = t[2],
                  let date = date(day: dd, monthYear: my) else { continue }
            let text = unescape(raw).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            out.append(Item(title: text, link: href.hasPrefix("http") ? href : base + href, date: date))
        }
        return out
    }

    /// "November 2026", "Νοέμβριος 2026" → that day, at noon (Athens).
    static func date(day: Int, monthYear: String) -> Date? {
        let parts = monthYear.split(separator: " ")
        guard parts.count == 2, let year = Int(parts[1]) else { return nil }
        let m = String(parts[0]).folding(options: .diacriticInsensitive, locale: nil).lowercased()
        guard let month = Alerts.months.first(where: { m.hasPrefix($0.0) })?.1 else { return nil }
        var c = DateComponents(); c.year = year; c.month = month; c.day = day; c.hour = 12
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return cal.date(from: c)
    }

    public static func unescape(_ s: String) -> String {
        var t = s
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#039;", "'"), ("&nbsp;", " "), ("\u{a0}", " "), ("&laquo;", "«"), ("&raquo;", "»")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        // numeric ones too: &#8220; “ and &#x2013; – (a notice's title showed them raw)
        while let r = t.range(of: #"&#[xX]?[0-9a-fA-F]+;"#, options: .regularExpression) {
            let code = t[r].dropFirst(2).dropLast()
            let n = code.first == "x" || code.first == "X" ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            t.replaceSubrange(r, with: n.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        return t
    }

    /// Latin and Greek capitals that look alike, as one: OASTH writes "04A" in its data and "04Α" in titles.
    static func canonical(_ s: String) -> String {
        let map: [Character: Character] = ["A": "Α", "B": "Β", "E": "Ε", "H": "Η", "I": "Ι", "K": "Κ", "M": "Μ", "N": "Ν",
                                           "O": "Ο", "P": "Ρ", "T": "Τ", "X": "Χ", "Y": "Υ", "Z": "Ζ"]
        return String(s.uppercased().map { map[$0] ?? $0 })
    }

    /// The known lines named in a title, as the app writes them.
    public static func lines(in title: String, known: Set<String>) -> Set<String> {
        guard let m = Alerts.groups(linesRx, title).first, let rest = m[2] else { return [] }
        let byCanon = Dictionary(known.map { (canonical($0), $0) }, uniquingKeysWith: { a, _ in a })
        var found = Set<String>()
        for g in Alerts.groups(Alerts.token, rest) {
            guard let tok = g[0] else { continue }
            // "4Α" or "04Α": OASTH's ids are zero-padded to two digits
            let digits = tok.prefix { $0.isNumber }, tail = tok.dropFirst(digits.count)
            for cand in [tok, (digits.count == 1 ? "0" + digits : String(digits)) + tail] {
                if let id = byCanon[canonical(String(cand))] { found.insert(id); break }
            }
        }
        return found
    }

    /// The service notices of the last two weeks, newest first (nil when neither page answered). The
    /// same notice is on both pages: the one in the app's language (`greek`) is kept.
    public static func fetch(known: Set<String>, greek: Bool = true, now: Date = Date()) async -> [ServiceAlert]? {
        var out: [ServiceAlert] = [], reached = false
        for (i, page) in (greek ? pages : pages.reversed()).enumerated() {
            var req = URLRequest(url: URL(string: page)!, timeoutInterval: 15)
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { continue }
            reached = true
            let found = notices(in: String(decoding: data, as: UTF8.self), known: known, now: now)
            // the other language's page has the same notices: only what the first page didn't have (two
            // different notices on one day both stay, as they're on the same page)
            let key = { (n: ServiceAlert) in "\(n.date.timeIntervalSince1970)|\(n.lines.sorted())|\(n.strike)" }
            let had = Set(out.map(key))
            out += i == 0 || out.isEmpty ? found : found.filter { !had.contains(key($0)) }
        }
        return reached ? out.sorted { $0.date > $1.date } : nil
    }

    /// One page's service notices still worth showing.
    static func notices(in html: String, known: Set<String>, now: Date) -> [ServiceAlert] {
        items(html).compactMap { it in
            let r = NSRange(it.title.startIndex..., in: it.title)
            guard now.timeIntervalSince(it.date) < Alerts.maxAge, serviceRx.firstMatch(in: it.title, range: r) != nil else { return nil }
            let strike = Alerts.strikeRx.firstMatch(in: it.title, range: r) != nil
            return ServiceAlert(title: it.title, link: it.link, date: it.date, lines: lines(in: it.title, known: known), strike: strike)
        }
    }
}
