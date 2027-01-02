import SwiftUI

/// Tab 3: Complete server-backed statistics across all synced data ("Alle Daten") and individual years.
@MainActor
struct StatsTabView: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var selectedYear: Int = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private static let monthLabels = ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]
    private static let fullMonthNames = ["Januar", "Februar", "März", "April", "Mai", "Juni",
                                         "Juli", "August", "September", "Oktober", "November", "Dezember"]
    private static let weekdayLabels = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    private var data: [String: JSONValue] {
        sync.statsByYear[selectedYear] ?? sync.localStats[selectedYear] ?? [:]
    }
    /// Not from the server: worked out on this phone.
    private var isLocal: Bool { sync.statsByYear[selectedYear] == nil }

    private var miles: Bool { sync.usesMiles }
    private var unitFactor: Double { miles ? 1609.344 : 1000.0 }
    private var unitLabel: String { miles ? "mi" : "km" }

    var body: some View {
        NavigationStack {
            Group {
                if !sync.paired && data.isEmpty {
                    ContentUnavailableView(
                        "Nicht verbunden",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Verbinde die App unter „Konto“ mit deinem Webkonto, um Statistiken über alle Daten zu sehen. Ohne Webkonto zählen hier die Aufnahmen auf diesem iPhone.")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            yearPickerBar

                            if data.isEmpty {
                                if sync.loadingStatsYear == selectedYear || sync.running {
                                    ProgressView("Lade Statistik vom Server …")
                                        .padding(.top, 48)
                                } else {
                                    ContentUnavailableView(
                                        sync.state.lastError != nil ? "Statistik nicht geladen" : "Noch keine Statistik",
                                        systemImage: sync.state.lastError != nil ? "exclamationmark.triangle" : "chart.bar",
                                        description: Text(sync.state.lastError ?? "Nach dem ersten Abgleich erscheinen hier alle Kennzahlen aus deinem Webkonto.")
                                    )
                                    Button("Jetzt abgleichen") {
                                        Task {
                                            await sync.sync(manual: true)
                                            await sync.loadStats(for: selectedYear, force: true)
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .foregroundStyle(LHTheme.onAccent)
                                }
                            } else {
                                sourceNote
                                CardColumns {
                                    overviewCard
                                    GoalsCard()
                                    NavigationLink { DaysView() } label: {
                                        HStack {
                                            Label("Tage im Kalender", systemImage: "calendar").font(.headline)
                                            Spacer()
                                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                        .trackerCard()
                                    }
                                    .buttonStyle(PressableStyle())
                                    NavigationLink { YearStoryView(year: selectedYear) } label: {
                                        HStack(spacing: 12) {
                                            Explained("Dein Jahr", "Verlauf gegen das Vorjahr, auch als Bild zum Teilen.")
                                            Spacer()
                                            Image(systemName: "chart.line.uptrend.xyaxis").font(.title2).foregroundStyle(LHTheme.accent)
                                        }
                                        .contentShape(Rectangle())
                                        .trackerCard()
                                    }
                                    .buttonStyle(PressableStyle())
                                    NavigationLink { YearReliefView() } label: {
                                        HStack(spacing: 12) {
                                            Explained("Jahresgebirge in 3D", "Jeder Tag ein Berg. Drehen und antippen.")
                                            Spacer()
                                            Image(systemName: "mountain.2.fill").font(.title2).foregroundStyle(LHTheme.accent)
                                        }
                                        .contentShape(Rectangle())
                                        .trackerCard()
                                    }
                                    .buttonStyle(PressableStyle())
                                    LookBackCard()
                                    if selectedYear == 0 {
                                        yearsChartCard
                                    } else {
                                        monthsChartCard
                                    }
                                    weekdaysChartCard
                                    recordsCard
                                    modesCard
                                    sourcesCard
                                    placesCard
                                }
                            }
                        }
                        .animation(still ? nil : .smooth, value: selectedYear)
                        .pageWidth()
                        .padding()
                        .padding(.bottom, 72)
                    }
                    .background(LHTheme.bg)
                    .refreshable {
                        await sync.sync(manual: true)
                        await sync.loadStats(for: selectedYear, force: true)
                    }
                }
            }
            .navigationTitle("Statistik")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if sync.paired {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task {
                                await sync.sync(manual: true)
                                await sync.loadStats(for: selectedYear, force: true)
                            }
                        } label: {
                            if sync.running || sync.loadingStatsYear == selectedYear {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(sync.running)
                        .accessibilityLabel("Statistik aktualisieren")
                    }
                }
            }
            .task(id: "\(selectedYear)-\(sync.paired)-\(sync.revision)") {
                if isLocal { await sync.loadLocalStats(for: selectedYear) }
                guard sync.paired else { return }
                await sync.loadStats(for: selectedYear)
            }
        }
    }

    private var sourceNote: some View {
        let text: String
        if !isLocal {
            text = sync.state.lastSync.map { "Aus deinem Webkonto · Stand \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Aus deinem Webkonto"
        } else if sync.localStatsMissing > 0 {
            text = "Auf diesem Gerät berechnet · \(sync.localStatsMissing) Strecken noch nicht geladen"
        } else {
            text = "Auf diesem Gerät berechnet"
        }
        return Label(text, systemImage: isLocal ? "iphone" : "icloud")
            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Period selector

    private var yearPickerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                periodChip(title: "Alle Daten", year: 0)
                ForEach(sync.availableYears, id: \.self) { year in
                    periodChip(title: String(year), year: year)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func periodChip(title: String, year: Int) -> some View {
        let active = selectedYear == year
        return Button {
            selectedYear = year
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(active ? LHTheme.accent : LHTheme.surface,
                            in: Capsule())
                .overlay(Capsule().stroke(active ? Color.clear : LHTheme.line, lineWidth: 1))
                .foregroundStyle(active ? LHTheme.onAccent : LHTheme.ink)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Overview KPIs

    private var overviewCard: some View {
        let metres = num("metres")
        let seconds = num("seconds")
        let activeDays = Int(num("active_days"))
        let perDay = num("per_active_day")
        let climb = num("climb")
        let down = num("down")
        let points = Int(num("points"))
        let tracks = Int(num("tracks"))
        let photos = Int(num("photos"))
        let streak = Int(num("streak"))
        let currentStreak = Int(num("current_streak"))
        let delta = num("delta_metres")

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedYear == 0 ? "Gesamtstrecke" : "Strecke \(selectedYear)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(LHFormat.distance(metres, miles: miles))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .monospacedDigit().counting(metres)
                }
                Spacer()
                if selectedYear != 0 && delta != 0 {
                    let sign = delta > 0 ? "+" : "−"
                    Label("\(sign)\(LHFormat.distance(abs(delta), miles: miles))",
                          systemImage: delta > 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background((delta > 0 ? Color.green : Color.orange).opacity(0.16), in: Capsule())
                        .foregroundStyle(delta > 0 ? .green : .orange)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                kpiTile("Aktive Tage", value: "\(activeDays)", icon: "calendar")
                kpiTile("Ø pro Tag", value: LHFormat.distance(perDay, miles: miles), icon: "gauge.medium")
                kpiTile("Dauer", value: LHFormat.duration(seconds), icon: "clock")
                kpiTile("Aufstieg", value: LHFormat.altitude(climb, miles: miles), icon: "arrow.up.right")
                kpiTile("Abstieg", value: LHFormat.altitude(down, miles: miles), icon: "arrow.down.right")
                kpiTile("Serie", value: currentStreak > 0 ? "\(currentStreak) / \(streak) T." : streak == 1 ? "1 Tag" : "\(streak) Tage", icon: "flame")
                kpiTile("Strecken", value: tracks.formatted(), icon: "point.topleft.down.curvedto.point.bottomright.up")
                kpiTile("GPS-Punkte", value: points.formatted(), icon: "mappin.and.ellipse")
                kpiTile("Fotos", value: photos.formatted(), icon: "photo")
            }
        }
        .trackerCard()
    }

    private func kpiTile(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(LHTheme.surface2, in: RoundedRectangle(cornerRadius: LHTheme.Radius.control))
    }

    // MARK: - Charts

    @ViewBuilder
    private var yearsChartCard: some View {
        let items = yearsSeries()
        if !items.isEmpty { BarsCard(title: "Jahresvergleich", items: items, unit: unitLabel) }
    }

    @ViewBuilder
    private var monthsChartCard: some View {
        let items = monthsSeries()
        if items.contains(where: { $0.value > 0 }) { BarsCard(title: "Monate \(String(selectedYear))", items: items, unit: unitLabel) }
    }

    @ViewBuilder
    private var weekdaysChartCard: some View {
        let items = weekdaysSeries()
        if items.contains(where: { $0.value > 0 }) { BarsCard(title: "Wochentage", items: items, unit: unitLabel, height: 160) }
    }

    // MARK: - Records, Modes, Sources, Places

    @ViewBuilder
    private var recordsCard: some View {
        let longest = obj("longest_day")
        let steepest = obj("steepest_day")
        let bestMonth = Int(num("best_month")), streak = Int(num("streak"))
        if longest != nil || streak > 1 || steepest != nil || (1...12).contains(bestMonth) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Rekorde")
                    .font(.headline)
                if let longest, let day = str(longest["day"]), let m = dbl(longest["metres"]) {
                    recordRow(icon: "trophy.fill", color: .orange, title: "Längster Tag",
                              detail: day, value: LHFormat.distance(m, miles: miles))
                }
                if let steepest, let day = str(steepest["day"]), let c = dbl(steepest["climb"]), c > 0 {
                    recordRow(icon: "mountain.2.fill", color: .green, title: "Meiste Höhenmeter",
                              detail: day, value: LHFormat.altitude(c, miles: miles))
                }
                if streak > 1 {
                    recordRow(icon: "flame.fill", color: .red, title: "Längste Serie",
                              detail: "Tage hintereinander unterwegs", value: "\(streak) Tage")
                }
                if (1...12).contains(bestMonth) {
                    recordRow(icon: "star.fill", color: .blue, title: "Stärkster Monat",
                              detail: Self.fullMonthNames[bestMonth - 1],
                              value: monthDistanceText(bestMonth - 1))
                }
            }
            .trackerCard()
        }
    }

    private func recordRow(icon: String, color: Color, title: String, detail: String, value: String) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    @ViewBuilder
    private var modesCard: some View {
        let items = sortedDict("modes")
        if !items.isEmpty {
            let maxVal = items.first?.value ?? 1
            VStack(alignment: .leading, spacing: 10) {
                Text("Fortbewegung")
                    .font(.headline)
                ForEach(items, id: \.key) { item in
                    distributionRow(label: LHFormat.modeName(item.key),
                                    metres: item.value,
                                    fraction: maxVal > 0 ? item.value / maxVal : 0,
                                    color: LHTheme.accent)
                }
            }
            .trackerCard()
        }
    }

    @ViewBuilder
    private var sourcesCard: some View {
        let items = sortedDict("sources")
        if !items.isEmpty {
            let maxVal = items.first?.value ?? 1
            VStack(alignment: .leading, spacing: 10) {
                Text("Datenquellen")
                    .font(.headline)
                ForEach(items, id: \.key) { item in
                    distributionRow(label: LHFormat.sourceName(item.key),
                                    metres: item.value,
                                    fraction: maxVal > 0 ? item.value / maxVal : 0,
                                    color: .indigo)
                }
            }
            .trackerCard()
        }
    }

    private func distributionRow(label: String, metres: Double, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.subheadline)
                Spacer()
                Text(LHFormat.distance(metres, miles: miles))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LHTheme.surface2)
                    Capsule().fill(color.gradient)
                        .frame(width: max(6, geo.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 7)
        }
    }

    @ViewBuilder
    private var placesCard: some View {
        let places = placesList()
        if !places.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Häufige Orte")
                    .font(.headline)
                ForEach(places.prefix(12)) { place in
                    HStack(alignment: .top) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.red)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                            if let span = place.spanText {
                                Text(span)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(place.visits) Besuche")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                            if place.hours > 0 {
                                Text("\(place.hours.formatted(.number.precision(.fractionLength(0...1)))) h")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                    if place.id != places.prefix(12).last?.id {
                        Divider()
                    }
                }
            }
            .trackerCard()
        }
    }

    // MARK: - JSON extraction helpers

    private struct NamedValue { let key: String; let value: Double }
    private struct PlaceRow: Identifiable {
        let id: String
        let name: String
        let visits: Int
        let hours: Double
        let spanText: String?
    }

    private func num(_ key: String) -> Double { dbl(data[key]) ?? 0 }
    private func obj(_ key: String) -> [String: JSONValue]? {
        if case .object(let d)? = data[key] { return d }
        return nil
    }
    private func dbl(_ v: JSONValue?) -> Double? {
        if case .number(let n)? = v { return n }
        return nil
    }
    private func str(_ v: JSONValue?) -> String? {
        if case .string(let s)? = v { return s }
        return nil
    }

    private func yearsSeries() -> [BarItem] {
        guard case .object(let map)? = data["years"] else { return [] }
        return map.compactMap { k, v -> (Int, Double)? in
            guard let y = Int(k), let m = dbl(v) else { return nil }
            return (y, m / unitFactor)
        }
        .sorted { $0.0 < $1.0 }
        .enumerated()
        .map { BarItem(id: $0.offset, label: String($0.element.0), value: $0.element.1) }
    }

    private func monthsSeries() -> [BarItem] {
        guard case .array(let arr)? = data["months"] else { return [] }
        return arr.prefix(12).enumerated().map { idx, val in
            BarItem(id: idx, label: Self.monthLabels[idx], value: (dbl(val) ?? 0) / unitFactor)
        }
    }

    private func monthDistanceText(_ index: Int) -> String {
        guard case .array(let arr)? = data["months"], arr.indices.contains(index),
              let m = dbl(arr[index]) else { return "" }
        return LHFormat.distance(m, miles: miles)
    }

    private func weekdaysSeries() -> [BarItem] {
        guard case .array(let arr)? = data["weekdays"] else { return [] }
        return arr.prefix(7).enumerated().map { idx, val in
            BarItem(id: idx, label: Self.weekdayLabels[idx], value: (dbl(val) ?? 0) / unitFactor)
        }
    }

    private func sortedDict(_ key: String) -> [NamedValue] {
        guard case .object(let map)? = data[key] else { return [] }
        return map.compactMap { k, v in
            guard let n = dbl(v), n > 0 else { return nil }
            return NamedValue(key: k, value: n)
        }
        .sorted { $0.value > $1.value }
    }

    private func placesList() -> [PlaceRow] {
        guard case .array(let arr)? = data["places"] else { return [] }
        return arr.enumerated().compactMap { idx, item in
            guard case .object(let d) = item else { return nil }
            let rawName = str(d["name"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (rawName?.isEmpty == false) ? rawName! : "Ort \(idx + 1)"
            let visits = Int(dbl(d["visits"]) ?? 0)
            let hours = dbl(d["hours"]) ?? 0
            let first = str(d["first"])
            let last = str(d["last"])
            let span: String?
            if let f = first, let l = last, f != l { span = "\(f) – \(l)" }
            else { span = first ?? last }
            return PlaceRow(id: "\(idx)-\(name)", name: name, visits: visits, hours: hours, spanText: span)
        }
    }
}
