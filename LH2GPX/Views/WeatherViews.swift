import Charts
import CoreLocation
import SwiftUI
import WeatherKit

// MARK: - Bausteine

/// Ein Wert mit Symbol in der Detail-Übersicht.
struct WeatherFact: View {
    let title: LocalizedStringKey
    let value: String
    let symbol: String
    var detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.weather)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(Theme.ink2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Pflichtangabe „ Weather“ mit Link zu den Datenquellen.
struct WeatherAttributionView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    var body: some View {
        Group {
            if let attribution {
                Link(destination: attribution.legalPageURL) {
                    AsyncImage(url: colorScheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Text("Apple Weather").font(.caption2)
                    }
                    .frame(height: 12)
                }
                .accessibilityLabel(Text("Apple Weather – Datenquellen"))
            } else {
                Text("Apple Weather").font(.caption2).foregroundStyle(Theme.ink2)
            }
        }
        .task { attribution = try? await WeatherService.shared.attribution }
    }
}

/// Temperaturverlauf und Regenwahrscheinlichkeit über Stunden.
struct HourlyWeatherChart: View {
    let hours: [HourWeather]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Chart(hours, id: \.date) { hour in
                AreaMark(
                    x: .value("Zeit", hour.date),
                    yStart: .value("Basis", minTemperature),
                    yEnd: .value("Temperatur", temperature(hour))
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(.linearGradient(
                    colors: [Theme.weather.opacity(0.35), Theme.weather.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom
                ))
                LineMark(x: .value("Zeit", hour.date), y: .value("Temperatur", temperature(hour)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Theme.weather)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            .chartYScale(domain: minTemperature...maxTemperature)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = value.as(Double.self) { Text("\(Int(number.rounded()))°") }
                    }
                }
            }
            .frame(height: 130)

            Chart(hours, id: \.date) { hour in
                BarMark(x: .value("Zeit", hour.date, unit: .hour), y: .value("Regen", hour.precipitationChance))
                    .foregroundStyle(Theme.weather.opacity(0.6))
                    .cornerRadius(2)
            }
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 0.5, 1]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = value.as(Double.self) { Text(Formatting.percent(number)) }
                    }
                }
            }
            .chartXAxis(.hidden)
            .frame(height: 50)
            .accessibilityLabel(Text("Regenwahrscheinlichkeit pro Stunde"))
        }
    }

    private func temperature(_ hour: HourWeather) -> Double {
        Formatting.temperatureValue(hour.temperature.converted(to: .celsius).value)
    }

    private var minTemperature: Double { (hours.map(temperature).min() ?? 0).rounded(.down) - 2 }
    private var maxTemperature: Double { (hours.map(temperature).max() ?? 20).rounded(.up) + 2 }
}

// MARK: - Tag

/// Wetter eines vergangenen Tages im Tag-Detail.
struct DayWeatherCard: View {
    let detail: DayWeatherDetail
    var insight: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let daily = detail.day {
                HStack(spacing: Theme.Spacing.m) {
                    Image(systemName: daily.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 34))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(daily.condition.description)
                            .font(.display(.headline))
                            .foregroundStyle(Theme.ink)
                        Text("\(Formatting.temperature(daily.lowTemperature)) – \(Formatting.temperature(daily.highTemperature))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink2)
                    }
                    Spacer()
                }
            }

            if let insight {
                Label {
                    Text(insight)
                        .font(.callout)
                        .foregroundStyle(Theme.ink)
                } icon: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Theme.weather)
                }
                .accessibilityLabel(Text("Wetter-Einordnung: \(insight)"))
            }

            if detail.hours.count > 3 {
                HourlyWeatherChart(hours: detail.hours)
            }

            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: Theme.Spacing.m) {
                GridRow {
                    WeatherFact(title: "Niederschlag", value: Formatting.precipitation(detail.precipitationTotal), symbol: "drop.fill",
                                detail: detail.day.map { String(localized: "Wahrscheinlichkeit \(Formatting.percent($0.precipitationChance))") })
                    if let daily = detail.day {
                        WeatherFact(title: "Wind", value: Formatting.speed(daily.wind.speed), symbol: "wind",
                                    detail: detail.maxGust.map { String(localized: "Böen bis \(Formatting.speed($0))") } ?? daily.wind.compassDirection.description)
                    }
                }
                GridRow {
                    if let uv = detail.maxUV {
                        WeatherFact(title: "UV-Index", value: "\(uv)", symbol: "sun.max.fill", detail: detail.day?.uvIndex.category.description)
                    }
                    if let humidity = detail.averageHumidity {
                        WeatherFact(title: "Luftfeuchte", value: Formatting.percent(humidity), symbol: "humidity.fill")
                    }
                }
                if let daily = detail.day {
                    GridRow {
                        if let sunrise = daily.sun.sunrise, let sunset = daily.sun.sunset {
                            WeatherFact(title: "Sonne", value: "\(sunrise.formatted(date: .omitted, time: .shortened)) – \(sunset.formatted(date: .omitted, time: .shortened))",
                                        symbol: "sunrise.fill", detail: Formatting.duration(sunset.timeIntervalSince(sunrise)))
                        }
                        WeatherFact(title: "Mond", value: daily.moon.phase.description, symbol: daily.moon.phase.symbolName)
                    }
                }
            }

            HStack {
                Spacer()
                WeatherAttributionView()
            }
        }
        .cardStyle()
    }
}

// MARK: - Karte: Wetter jetzt

/// Kontrastreiche Kartenfläche mit aktuellem Wetter.
struct MapWeatherChip: View {
    @Environment(\.colorScheme) private var scheme
    let model: LiveWeatherModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) {
                if let current = model.weather?.currentWeather {
                    Image(systemName: current.symbolName)
                        .symbolRenderingMode(.multicolor)
                    Text(Formatting.temperature(current.temperature))
                        .font(.display(.subheadline))
                        .monospacedDigit()
                    if let alerts = model.weather?.weatherAlerts, !alerts.isEmpty {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                } else if model.isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "cloud.sun")
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight:48)
            .foregroundStyle(MapChrome.ink(scheme))
            .mapChrome(in:.capsule)
        }
        .buttonStyle(MotionPressStyle())
        .accessibilityLabel(Text("Wetter"))
    }
}

/// Wetter am aktuellen Ort: jetzt, nächste Stunde, 24 Stunden, 10 Tage, Warnungen.
struct LiveWeatherSheet: View {
    let model: LiveWeatherModel
    let fallback: CLLocation?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if let weather = model.weather {
                        currentSection(weather.currentWeather, today: weather.dailyForecast.first)
                        if let alerts = weather.weatherAlerts, !alerts.isEmpty {
                            alertsSection(alerts)
                        }
                        if let minutes = weather.minuteForecast, minutes.contains(where: { $0.precipitationChance > 0.1 }) {
                            minuteSection(Array(minutes))
                        }
                        hourlySection(Array(weather.hourlyForecast.filter { $0.date >= .now.addingTimeInterval(-3600) }.prefix(24)))
                        dailySection(Array(weather.dailyForecast.prefix(10)))
                        detailsSection(weather.currentWeather, today: weather.dailyForecast.first)
                        HStack {
                            Spacer()
                            WeatherAttributionView()
                        }
                    } else if let error = model.errorText {
                        ContentUnavailableView(error, systemImage: "cloud.slash")
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, Theme.Spacing.xxl)
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.background)
            .navigationTitle(model.placeName ?? String(localized: "Wetter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .refreshable { await model.refresh(fallback: fallback, force: true) }
        }
    }

    private func currentSection(_ current: CurrentWeather, today: DayWeather?) -> some View {
        HStack(alignment: .center, spacing: Theme.Spacing.l) {
            Image(systemName: current.symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 56))
            VStack(alignment: .leading, spacing: 2) {
                Text(Formatting.temperature(current.temperature))
                    .font(.system(size: 48, weight: .semibold).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(current.condition.description)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Group {
                    if let today {
                        Text("H: \(Formatting.temperature(today.highTemperature))  T: \(Formatting.temperature(today.lowTemperature))  · gefühlt \(Formatting.temperature(current.apparentTemperature))")
                    } else {
                        Text("gefühlt \(Formatting.temperature(current.apparentTemperature))")
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 0)
        }
        .cardStyle()
    }

    private func alertsSection(_ alerts: [WeatherAlert]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(alerts, id: \.detailsURL) { alert in
                Link(destination: alert.detailsURL) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.summary).font(.subheadline.weight(.semibold))
                            Text("\(alert.severity.description) · \(alert.source)")
                                .font(.caption)
                                .foregroundStyle(Theme.ink2)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(Theme.ink)
            }
        }
        .cardStyle()
    }

    private func minuteSection(_ minutes: [MinuteWeather]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("Regen in der nächsten Stunde", systemImage: "cloud.rain")
                .font(.subheadline.weight(.semibold))
            Chart(minutes, id: \.date) { minute in
                AreaMark(x: .value("Zeit", minute.date), y: .value("Regen", minute.precipitationChance))
                    .foregroundStyle(Theme.weather.opacity(0.5))
                    .interpolationMethod(.monotone)
            }
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 0.5, 1]) { value in
                    AxisGridLine()
                    AxisValueLabel { if let n = value.as(Double.self) { Text(Formatting.percent(n)) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .minute, count: 15)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .frame(height: 90)
        }
        .cardStyle()
    }

    private func hourlySection(_ hours: [HourWeather]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label("Nächste 24 Stunden", systemImage: "clock")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.l) {
                    ForEach(hours, id: \.date) { hour in
                        VStack(spacing: Theme.Spacing.xs) {
                            Text(hour.date, format: .dateTime.hour())
                                .font(.caption)
                                .foregroundStyle(Theme.ink2)
                            Image(systemName: hour.symbolName)
                                .symbolRenderingMode(.multicolor)
                                .frame(height: 24)
                            Text(Formatting.temperature(hour.temperature))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text(hour.precipitationChance >= 0.1 ? Formatting.percent(hour.precipitationChance) : " ")
                                .font(.caption2)
                                .foregroundStyle(Theme.weather)
                        }
                    }
                }
            }
            if hours.count > 3 {
                HourlyWeatherChart(hours: hours)
            }
        }
        .cardStyle()
    }

    private func dailySection(_ days: [DayWeather]) -> some View {
        let low = days.map { $0.lowTemperature.converted(to: .celsius).value }.min() ?? 0
        let high = days.map { $0.highTemperature.converted(to: .celsius).value }.max() ?? 1
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("10 Tage", systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
            ForEach(days, id: \.date) { day in
                HStack(spacing: Theme.Spacing.m) {
                    Text(Calendar.current.isDateInToday(day.date) ? String(localized: "Heute") : day.date.formatted(.dateTime.weekday(.abbreviated)))
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: day.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .frame(width: 28)
                    Text(day.precipitationChance >= 0.1 ? Formatting.percent(day.precipitationChance) : "")
                        .font(.caption)
                        .foregroundStyle(Theme.weather)
                        .frame(width: 36, alignment: .leading)
                    Text(Formatting.temperature(day.lowTemperature))
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 40, alignment: .trailing)
                    TemperatureRangeBar(
                        low: day.lowTemperature.converted(to: .celsius).value,
                        high: day.highTemperature.converted(to: .celsius).value,
                        domain: low...max(high, low + 1)
                    )
                    Text(Formatting.temperature(day.highTemperature))
                        .frame(width: 40, alignment: .leading)
                }
                .font(.subheadline)
                .monospacedDigit()
            }
        }
        .cardStyle()
    }

    private func detailsSection(_ current: CurrentWeather, today: DayWeather?) -> some View {
        Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: Theme.Spacing.m) {
            GridRow {
                WeatherFact(title: "Wind", value: Formatting.speed(current.wind.speed), symbol: "wind",
                            detail: [current.wind.compassDirection.abbreviation, current.wind.gust.map { String(localized: "Böen \(Formatting.speed($0))") }]
                                .compactMap { $0 }.joined(separator: " · "))
                WeatherFact(title: "UV-Index", value: "\(current.uvIndex.value)", symbol: "sun.max.fill", detail: current.uvIndex.category.description)
            }
            GridRow {
                WeatherFact(title: "Luftfeuchte", value: Formatting.percent(current.humidity), symbol: "humidity.fill",
                            detail: String(localized: "Taupunkt \(Formatting.temperature(current.dewPoint))"))
                WeatherFact(title: "Luftdruck", value: current.pressure.formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))),
                            symbol: "gauge.with.dots.needle.33percent", detail: current.pressureTrend.description)
            }
            GridRow {
                WeatherFact(title: "Sicht", value: Formatting.distance(current.visibility.converted(to: .meters).value), symbol: "eye.fill")
                WeatherFact(title: "Bewölkung", value: Formatting.percent(current.cloudCover), symbol: "cloud.fill")
            }
            if let today, let sunrise = today.sun.sunrise, let sunset = today.sun.sunset {
                GridRow {
                    WeatherFact(title: "Sonnenaufgang", value: sunrise.formatted(date: .omitted, time: .shortened), symbol: "sunrise.fill")
                    WeatherFact(title: "Sonnenuntergang", value: sunset.formatted(date: .omitted, time: .shortened), symbol: "sunset.fill")
                }
            }
            if let today {
                GridRow {
                    WeatherFact(title: "Mond", value: today.moon.phase.description, symbol: today.moon.phase.symbolName)
                    WeatherFact(title: "Regen heute", value: Formatting.percent(today.precipitationChance), symbol: "drop.fill")
                }
            }
        }
        .cardStyle()
    }
}

/// Balken für Tiefst- bis Höchstwert innerhalb der 10 Tage.
private struct TemperatureRangeBar: View {
    let low: Double
    let high: Double
    let domain: ClosedRange<Double>

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let span = domain.upperBound - domain.lowerBound
            let start = (low - domain.lowerBound) / span * width
            let end = (high - domain.lowerBound) / span * width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule()
                    .fill(.linearGradient(colors: [Theme.weather, .orange], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, end - start))
                    .offset(x: start)
            }
        }
        .frame(height: 6)
    }
}
