import BusMakroKit
import SwiftUI

/// The kinds of line, worked out from the number and the name (OASA's list has no type field).
enum LineKind: String, CaseIterable, Identifiable {
    case trolley, express, airport, night, bus
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .trolley: "Trolleys"
        case .express: "Express"
        case .airport: "Airport"
        case .night: "Night"
        case .bus: "Buses"
        }
    }
    var icon: String {
        switch self {
        case .trolley: "bolt.fill"
        case .express: "hare.fill"
        case .airport: "airplane"
        case .night: "moon.fill"
        case .bus: "bus.fill"
        }
    }

    static func of(_ l: LineSummary) -> LineKind {
        let id = l.id.uppercased()
        let name = (l.name + " " + (l.nameEnglish ?? "")).uppercased()
        let first = id.first.map(String.init) ?? ""
        if name.contains("ΑΕΡΟΔΡ") || name.contains("ΑΕΡΟΛΙΜ") || name.contains("AIRPORT")
            || ["93", "95", "96", "97"].contains(where: { id == "X" + $0 || id == "Χ" + $0 }) { return .airport }
        if name.contains("NIGHT") || name.contains("ΝΥΧΤ") { return .night }
        // trolleys are 1-25 with no leading zero (buses are 021, 040, 550…)
        if let n = Int(id), !id.hasPrefix("0"), n <= 25 { return .trolley }
        if ["X", "Χ", "E", "Ε"].contains(first) { return .express }
        return .bus
    }
}

/// "Browse a line…": a searchable list, grouped: your lines, then
/// every line by kind. Replaces a menu of some 300 lines in number order.
struct LineBrowser: View {
    @Bindable var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private func open(_ id: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        dismiss()
        withAnimation { model.openLine(id, at: nil) }
    }
    private func summary(_ id: String) -> LineSummary { model.lines.first { $0.id == id } ?? LineSummary(id: id) }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { groups } else { results }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Line number or name"))
            .animation(.easeInOut(duration: 0.2), value: query.isEmpty)
            .navigationTitle("Lines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: LineKind.self) { kind in
                List(model.lines.filter { LineKind.of($0) == kind }) { l in row(l) }
                    .navigationTitle(kind.title)
            }
        }
    }

    @ViewBuilder private var groups: some View {
        if !model.favouriteLines.isEmpty {
            Section { ForEach(model.favouriteLines, id: \.self) { row(summary($0)) } } header: { Label("Your Lines", systemImage: "star.fill") }
        }
        Section("All Lines") {
            ForEach(LineKind.allCases) { kind in
                let n = model.lines.filter { LineKind.of($0) == kind }.count
                if n > 0 {
                    NavigationLink(value: kind) {
                        Label { HStack { Text(kind.title); Spacer(); Text("\(n)").foregroundStyle(.secondary) } } icon: { Image(systemName: kind.icon) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let q = Translit.normalize(query), k = Translit.lineKey(query)
        let hits = model.lines.filter { (!k.isEmpty && Translit.lineKey($0.id).hasPrefix(k)) || (q.count > 1 && Translit.normalize($0.shown).contains(q)) }
            .sorted { (Translit.lineKey($0.id) == k ? 0 : 1, $0.id) < (Translit.lineKey($1.id) == k ? 0 : 1, $1.id) }
        if hits.isEmpty { Text("No line matches").foregroundStyle(.secondary) }
        ForEach(hits.prefix(60)) { row($0) }
    }

    private func row(_ l: LineSummary) -> some View {
        Button { open(l.id) } label: {
            HStack(spacing: 12) {
                LineBadge(line: l.id)
                VStack(alignment: .leading, spacing: 2) {
                    if let nick = model.nicknames["line:\(l.id)"] {
                        Text(nick).font(.scaled(15, .semibold))
                        Text(l.shown).font(.scaled(11)).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text(l.shown).font(.scaled(13, .semibold)).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if !model.alerts(for: [l.id]).isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Service notice")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// OASA's whole-network notices (the ⚠ beside "Browse a line…"): tap one to read it on oasa.gr,
/// swipe it left (or long-press) to hide it.
struct NoticesSheet: View {
    @Bindable var model: Model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM"; return f }()
    @AppStorage("noticesCalendar") private var calendar = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Picker("View", selection: $calendar) {
                    Text("List").tag(false)
                    Text("Calendar").tag(true)
                }
                .pickerStyle(.segmented).padding(.horizontal, Style.gap).padding(.top, 4)
                if calendar {
                    NoticesCalendar(alerts: model.allAlerts, cards: { cards($0) }).padding(Style.gap)
                } else {
                VStack(alignment: .leading, spacing: 8) {
                    group(nil, model.networkAlerts)
                    group(String(localized: "Your lines"), model.yourLineAlerts)
                    if !model.otherLineAlerts.isEmpty {
                        DisclosureGroup(String(localized: "Other lines (\(model.otherLineAlerts.count))")) {
                            VStack(spacing: 8) { cards(model.otherLineAlerts) }.padding(.top, 6)
                        }
                        .font(.scaled(13, .semibold)).tint(.secondary).padding(.top, 6)
                    }
                    if model.networkAlerts.isEmpty && model.yourLineAlerts.isEmpty && model.otherLineAlerts.isEmpty {
                        Text("No notices right now.").font(.scaled(13)).foregroundStyle(.secondary).padding(.top, 30)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Swipe a notice left to hide it.").font(.scaled(11)).foregroundStyle(.subtle).padding(.top, 4)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(Style.gap)
                .animation(.spring(response: 0.35, dampingFraction: 0.9), value: (model.badgeAlerts + model.otherLineAlerts).map(\.id))
                }
            }
            .onAppear { model.watchedLines = AlertNotices.watchedLines() }  // favourites may have changed
            .navigationTitle("Service Notices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private func group(_ title: String?, _ alerts: [ServiceAlert]) -> some View {
        if !alerts.isEmpty {
            if let title {
                Text(title).textCase(.uppercase).font(.scaled(11, .semibold)).foregroundStyle(.subtle).padding(.top, 6).heading()
            }
            cards(alerts)
        }
    }

    func cards(_ alerts: [ServiceAlert]) -> some View {
        ForEach(alerts) { a in
            AlertCard(alert: a, onHide: { model.hide($0) }, onLine: { line in
                dismiss()
                model.searchActive = false
                model.openLine(line, at: nil)
            })
                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
        }
    }
}

/// The notices by day: the next two weeks, each day with the notices about it (OASA's and the
/// metro and tram's), from the days their titles name; the ones naming no day under "Now".
struct NoticesCalendar<Cards: View>: View {
    let alerts: [ServiceAlert]
    let cards: ([ServiceAlert]) -> Cards

    private var days: [(day: Date, alerts: [ServiceAlert])] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let today = cal.startOfDay(for: Date())
        return (0..<14).compactMap { i in
            let d = cal.date(byAdding: .day, value: i, to: today)!
            let on = alerts.filter { a in a.days.contains { cal.isDate($0, inSameDayAs: d) } }
            return on.isEmpty ? nil : (d, on.sorted { $0.strike && !$1.strike })
        }
    }

    var body: some View {
        let undated = alerts.filter { $0.days.isEmpty }
        let byDay = days
        VStack(alignment: .leading, spacing: 8) {
            if byDay.isEmpty && undated.isEmpty {
                Text("No notices right now.").font(.scaled(13)).foregroundStyle(.secondary).padding(.top, 30).frame(maxWidth: .infinity)
            }
            ForEach(byDay, id: \.day) { d in
                header(Calendar.current.isDateInToday(d.day) ? String(localized: "Today") :
                       Calendar.current.isDateInTomorrow(d.day) ? String(localized: "Tomorrow") : noticeDayName.string(from: d.day).capitalized)
                cards(d.alerts)
            }
            if !undated.isEmpty {
                header(String(localized: "Now, no date given"))
                cards(undated)
            }
        }
    }

    private func header(_ t: String) -> some View {
        Text(t).textCase(.uppercase).font(.scaled(11, .semibold)).foregroundStyle(.subtle).padding(.top, 6).heading()
    }
}

/// "Τρίτη 17 Νοεμβρίου" / "Tuesday 17 November" for the calendar's days.
private let noticeDayName: DateFormatter = {
    let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEEE d MMMM"); f.timeZone = OASAClient.athens; return f
}()
