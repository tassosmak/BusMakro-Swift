import BusMakroKit
import SwiftUI

/// Search results in a glass card that drops down from the search field: lines, then stops (with the
/// lines that serve them). Choosing one closes the search and opens it in the bottom panel.
struct SearchResults: View {
    @Bindable var model: Model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                let lines = model.lineResults, stops = model.stopResults
                if !lines.isEmpty { sectionTitle("LINES") }
                ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                    Button { close(); model.rememberSearch(RecentSearch(kind: .line, id: l.id, title: l.id, subtitle: l.shown)); withAnimation { model.openLine(l.id, at: nil) } } label: { LineRow(line: l) }
                        .buttonStyle(.plain).appearing(i)
                }
                let stations = model.stationResults
                if !stations.isEmpty { sectionTitle("METRO AND TRAM") }
                ForEach(Array(stations.enumerated()), id: \.element.id) { i, r in
                    Button { close(); model.rememberSearch(RecentSearch(kind: .station, id: r.id, title: r.station.shown, subtitle: r.station.lines.joined(separator: " · "))); withAnimation { model.openStation(r.id) } } label: {
                        HStack(spacing: 10) {
                            StationPin(station: r.station)
                            Text(r.station.shown).font(.scaled(13, .semibold))
                            Spacer()
                            ForEach(r.station.lines, id: \.self) { RailBadge(line: $0, small: true) }
                        }
                        .padding(10)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Style.cardRadius))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Speak.join([String(localized: "Station \(r.station.shown)"),
                                                        r.station.lines.map { Rail.shared?.line($0)?.shown ?? $0 }.joined(separator: ", ")]))
                    }
                    .buttonStyle(.plain).appearing(lines.count + i)
                }
                if model.stopIndex == nil {
                    Text("Preparing stop search…").font(.scaled(12)).foregroundStyle(.secondary).padding(.top, 12)
                } else if !stops.isEmpty {
                    sectionTitle("STOPS")
                }
                ForEach(Array(stops.enumerated()), id: \.element.stop.id) { i, r in
                    Button {
                        close()
                        model.rememberSearch(RecentSearch(kind: .stop, id: r.stop.id, title: r.stop.title,
                                                          subtitle: String(localized: "Stop \(r.stop.id) · Lines \(r.lines.prefix(6).joined(separator: ", "))"),
                                                          lat: r.stop.latitude, lon: r.stop.longitude))
                        model.open(r.stop)
                    } label: {
                        StopCard(stop: r.stop, metres: model.distance(to: r.stop),
                                 subtitle: String(localized: "Stop \(r.stop.id) · Lines \(r.lines.prefix(8).joined(separator: ", "))"))  // same-named stops told apart
                    }
                    .buttonStyle(.plain).appearing(lines.count + i)
                }
                if lines.isEmpty && stops.isEmpty && stations.isEmpty && model.stopIndex != nil {
                    Text("No results for \"\(model.searchText)\"").font(.scaled(12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 20)
                }
            }
            .padding(Style.gap)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .glass(RoundedRectangle(cornerRadius: Style.sheetRadius, style: .continuous))
    }

    /// Closing the search: field cleared, keyboard down, the panel comes back with the choice.
    private func close() {
        model.searchText = ""
        model.searchActive = false
    }

    private func sectionTitle(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.scaled(11, .semibold)).foregroundStyle(.secondary).padding(.top, 4).heading()
    }
}

/// With the search open and nothing typed yet: what you chose last time (lines, stations, stops).
struct RecentSearchList: View {
    @Bindable var model: Model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("RECENT").font(.scaled(11, .semibold)).foregroundStyle(.secondary).heading()
                    Spacer()
                    Button("Clear") { withAnimation(.smooth) { model.recentSearches = [] } }
                        .font(.scaled(12, .semibold))
                }
                .padding(.top, 4)
                ForEach(Array(model.recentSearches.enumerated()), id: \.element.id) { i, r in
                    Button {
                        model.searchText = ""; model.searchActive = false
                        withAnimation { model.openRecent(r) }
                    } label: { row(r) }
                    .buttonStyle(.plain)
                    .appearing(i)
                    .contextMenu {
                        Button("Remove", systemImage: "xmark", role: .destructive) {
                            withAnimation(.smooth) { model.recentSearches.removeAll { $0.id == r.id && $0.kind == r.kind } }
                        }
                    }
                }
            }
            .padding(Style.gap)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .glass(RoundedRectangle(cornerRadius: Style.sheetRadius, style: .continuous))
    }

    private func row(_ r: RecentSearch) -> some View {
        HStack(spacing: 10) {
            switch r.kind {
            case .line:
                Text(r.title).font(.scaled(13, .bold, design: .rounded)).foregroundStyle(.white)
                    .padding(.horizontal, 7).frame(minWidth: 44).frame(height: 26)
                    .background(.blue, in: RoundedRectangle(cornerRadius: 7))
            case .station:
                Image(systemName: "tram.fill.tunnel").frame(width: 44).foregroundStyle(.secondary)
            case .stop:
                Image(systemName: "mappin.circle.fill").frame(width: 44).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                // names looked up now, in the app's language (saved ones stay in the language of the day)
                let name = r.kind == .line ? (model.lines.first { $0.id == r.id }?.shown ?? r.subtitle)
                         : r.kind == .station ? (Rail.shared?.stations[r.id]?.shown ?? r.title) : r.title
                Text(name).font(.scaled(13, .semibold)).lineLimit(1)
                if r.kind != .line, !r.subtitle.isEmpty {
                    Text(r.subtitle).font(.scaled(11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "clock.arrow.circlepath").font(.scaled(11)).foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Style.cardRadius))
        .contentShape(Rectangle())
    }
}
