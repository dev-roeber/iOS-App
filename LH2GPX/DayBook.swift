import Foundation

// Statistics and look-backs from the copy on the phone (tested on Linux).

/// Sums per local day. Finished tracks do not change, so each is read only once.
actor DayBook {
    struct Sum: Codable, Equatable, Sendable {
        var metres = 0.0, seconds = 0.0, climb = 0.0, descent = 0.0
        var points = 0
        static func + (a: Sum, b: Sum) -> Sum {
            Sum(metres: a.metres + b.metres, seconds: a.seconds + b.seconds, climb: a.climb + b.climb,
                descent: a.descent + b.descent, points: a.points + b.points)
        }
    }
    struct Result: Equatable, Sendable {
        var days: [Date: Sum] = [:]
        var tracks = 0
        /// Tracks of the account whose points are not on the phone yet.
        var missing = 0
    }
    private struct Entry { let points: Int; let days: [Date: Sum] }
    private var known: [UUID: Entry] = [:]
    private var zone: TimeZone?

    /// `ranges` limits the work to tracks that touch one of them; nil means everything.
    func days(from store: SyncStore, in ranges: [DateInterval]? = nil, excluding running: UUID? = nil,
              calendar: Calendar = .current) -> Result {
        if zone != calendar.timeZone { known = [:]; zone = calendar.timeZone }
        var result = Result()
        func wanted(_ first: Date?, _ last: Date?) -> Bool {
            guard let first, let last else { return false }
            guard let ranges else { return true }
            return ranges.contains { first < $0.end && last >= $0.start }
        }
        func add(_ id: UUID, count: Int, digest: (file: URL, kind: String)? = nil, points: () -> [TrackPoint]) {
            let entry: Entry
            if let old = known[id], old.points == count { entry = old } else {
                if let file = digest?.file, let data = try? Data(contentsOf: file),
                   let saved = try? JSONDecoder().decode([Date: Sum].self, from: data) {
                    known[id] = Entry(points: count, days: saved)
                    return add(id, count: count, digest: nil, points: points)
                }
                let list = points()
                // Locked while a privacy zone is on its way: try again next time instead of remembering nothing.
                if list.isEmpty, count > 0 { result.missing += 1; return }
                entry = Entry(points: count, days: Self.sums(list, calendar: calendar))
                known[id] = entry
                if let digest, let data = try? JSONEncoder().encode(entry.days) { store.keepDigest(data, at: digest.file, of: id, digest.kind) }
            }
            let days = entry.days.filter { day, _ in ranges?.contains { day >= $0.start && day < $0.end } ?? true }
            guard !days.isEmpty else { return }
            result.tracks += 1
            result.days.merge(days, uniquingKeysWith: +)
        }
        // A recording that is still being uploaded exists twice; the copy on the phone is the complete one.
        let local = store.localRecordings().filter { $0.id != running }
        let localIDs = Set(local.map(\.id))
        for (id, track) in store.state.tracks {
            if Task.isCancelled { return result }
            if let client = track.client, localIDs.contains(client) || client == running { continue }
            guard wanted(track.first, track.last) else { continue }
            guard track.loaded else { result.missing += 1; continue }
            // Days depend on the time zone.
            let kind = "days\(calendar.timeZone.identifier.filter(\.isLetter))"
            add(id, count: track.points, digest: store.digestFile(id, kind).map { ($0, kind) }) { store.trackPoints(id) }
        }
        for recording in local where wanted(recording.first, recording.last) {
            add(recording.id, count: recording.points.count) { recording.points }
        }
        return result
    }

    static func sums(_ points: [TrackPoint], calendar: Calendar) -> [Date: Sum] {
        var result: [Date: Sum] = [:]
        var day: DateInterval?
        var part: [TrackPoint] = []
        func close() {
            guard let day, !part.isEmpty else { return }
            let m = TrackAnalytics.summarize(part)
            result[day.start] = result[day.start, default: Sum()] + Sum(metres: m.distanceMetres, seconds: m.movingSeconds,
                climb: m.ascentMetres, descent: m.descentMetres, points: m.pointCount)
        }
        for point in points {
            if day.map({ point.time >= $0.start && point.time < $0.end }) != true {
                close()
                part = []
                day = calendar.dateInterval(of: .day, for: point.time)
            }
            part.append(point)
        }
        close()
        return result
    }

    /// The tracks of one day as separate lines.
    func lines(of day: DateInterval, from store: SyncStore) -> [[TrackPoint]] {
        var result: [[TrackPoint]] = []
        let local = store.localRecordings()
        let localIDs = Set(local.map(\.id))
        func add(_ points: [TrackPoint]) {
            result += TrackPoint.sections(points.filter { $0.time >= day.start && $0.time < day.end }).filter { $0.count >= 2 }
        }
        for (id, track) in store.state.tracks where track.loaded {
            if let client = track.client, localIDs.contains(client) { continue }
            guard let first = track.first, let last = track.last, first < day.end, last >= day.start else { continue }
            add(store.trackPoints(id))
        }
        for recording in local { add(recording.points) }
        return result
    }
}

/// The same fields as /sync/stats, as far as the phone can work them out itself.
enum LocalStats {
    /// year 0 means all years.
    static func make(_ book: DayBook.Result, year: Int, today: Date = Date(), calendar: Calendar = .current) -> [String: JSONValue] {
        var iso = calendar
        iso.firstWeekday = 2
        let active = book.days.filter { day, sum in
            sum.metres > 0 && (year == 0 || iso.component(.year, from: day) == year)
        }
        guard !active.isEmpty else { return [:] }
        var months = [Double](repeating: 0, count: 12), weekdays = [Double](repeating: 0, count: 7)
        var years: [String: Double] = [:]
        var total = DayBook.Sum()
        for (day, sum) in active {
            total = total + sum
            months[iso.component(.month, from: day) - 1] += sum.metres
            weekdays[(iso.component(.weekday, from: day) + 5) % 7] += sum.metres
            years[String(iso.component(.year, from: day)), default: 0] += sum.metres
        }
        let sorted = active.keys.sorted()
        let run = streaks(sorted, today: today, calendar: iso)
        func number(_ value: Double) -> JSONValue { .number(value.rounded()) }
        var stats: [String: JSONValue] = [
            "year": .number(Double(year)), "metres": number(total.metres), "seconds": number(total.seconds),
            "climb": number(total.climb), "down": number(total.descent), "points": .number(Double(total.points)),
            "tracks": .number(Double(book.tracks)), "active_days": .number(Double(active.count)),
            "per_active_day": number(total.metres / Double(active.count)),
            "streak": .number(Double(run.best)), "current_streak": .number(Double(run.current)),
            "months": .array(months.map(number)), "weekdays": .array(weekdays.map(number)),
            "years": .object(years.mapValues(number)),
            "best_month": .number(Double((months.indices.max { months[$0] < months[$1] } ?? 0) + 1))
        ]
        if let longest = active.max(by: { $0.value.metres < $1.value.metres }) {
            stats["longest_day"] = .object(["day": .string(text(longest.key, calendar: iso)), "metres": number(longest.value.metres)])
        }
        if let steepest = active.max(by: { $0.value.climb < $1.value.climb }), steepest.value.climb > 0 {
            stats["steepest_day"] = .object(["day": .string(text(steepest.key, calendar: iso)), "climb": number(steepest.value.climb)])
        }
        return stats
    }

    static func text(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func streaks(_ days: [Date], today: Date, calendar: Calendar) -> (best: Int, current: Int) {
        var best = 0, run = 0
        var previous: Date?
        for day in days {
            let next = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            run = next == day ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        let start = calendar.startOfDay(for: today)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: start)
        return (best, previous == start || previous == yesterday ? run : 0)
    }
}

/// "Heute vor einem Jahr" and the monthly report.
enum LookBack {
    /// Same limit as the server.
    static let shortest = 300.0
    static let hour = 9

    struct Memory: Equatable, Identifiable, Sendable {
        var day: Date
        var years: Int
        var sum: DayBook.Sum
        var id: Date { day }
        var title: String { years == 1 ? "Heute vor einem Jahr" : "Heute vor \(years) Jahren" }
    }
    struct Month: Equatable, Sendable {
        var start: Date
        var sum: DayBook.Sum
        var activeDays: Int
        var longest: Date?
        var longestMetres: Double
        /// Same month of the year before and the month before.
        var yearBefore: Double
        var monthBefore: Double
    }
    struct Notice: Equatable, Sendable {
        /// The same on every device and on the server.
        var key: String
        var title: String
        var body: String
        var due: Date
        /// "day=2025-12-31" or "month=2026-12"
        var link: String
    }

    /// Same calendar day in earlier years, newest first.
    static func memories(on day: Date, first: Date?, in days: [Date: DayBook.Sum], calendar: Calendar) -> [Memory] {
        anniversaries(of: day, first: first, calendar: calendar).compactMap { past, years in
            guard let sum = days[past], sum.metres >= shortest else { return nil }
            return Memory(day: past, years: years, sum: sum)
        }
    }

    static func anniversaries(of day: Date, first: Date?, calendar: Calendar) -> [(Date, Int)] {
        let today = calendar.startOfDay(for: day)
        let wanted = calendar.dateComponents([.month, .day], from: today)
        return (1...60).compactMap { years -> (Date, Int)? in
            guard let past = calendar.date(byAdding: .year, value: -years, to: today), let first, past >= calendar.startOfDay(for: first),
                  // 29 February exists only every four years.
                  calendar.dateComponents([.month, .day], from: past) == wanted else { return nil }
            return (calendar.startOfDay(for: past), years)
        }
    }

    static func month(containing day: Date, in days: [Date: DayBook.Sum], calendar: Calendar) -> Month? {
        guard let range = calendar.dateInterval(of: .month, for: day) else { return nil }
        func total(_ offset: DateComponents) -> Double {
            guard let start = calendar.date(byAdding: offset, to: range.start),
                  let other = calendar.dateInterval(of: .month, for: start) else { return 0 }
            return days.reduce(0) { $1.key >= other.start && $1.key < other.end ? $0 + $1.value.metres : $0 }
        }
        let active = days.filter { $0.key >= range.start && $0.key < range.end && $0.value.metres > 0 }
        guard !active.isEmpty else { return nil }
        let longest = active.max { $0.value.metres < $1.value.metres }
        return Month(start: range.start, sum: active.values.reduce(DayBook.Sum(), +), activeDays: active.count,
                     longest: longest?.key, longestMetres: longest?.value.metres ?? 0,
                     yearBefore: total(DateComponents(year: -1)), monthBefore: total(DateComponents(month: -1)))
    }

    /// The days that `plan` needs, so that only few tracks have to be read.
    static func ranges(now: Date, first: Date?, ahead: Int = 14, calendar: Calendar) -> [DateInterval] {
        var result = (0..<ahead).flatMap { offset -> [DateInterval] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { return [] }
            return anniversaries(of: day, first: first, calendar: calendar).compactMap { calendar.dateInterval(of: .day, for: $0.0) }
        }
        for offset in [DateComponents(), DateComponents(month: -1), DateComponents(month: -2), DateComponents(year: -1),
                       DateComponents(year: -1, month: -1)] {
            if let day = calendar.date(byAdding: offset, to: now), let month = calendar.dateInterval(of: .month, for: day) { result.append(month) }
        }
        return result
    }

    /// Notices of the coming days. Planned again after every sync, so the numbers stay current.
    static func plan(now: Date, first: Date?, days: [Date: DayBook.Sum], ahead: Int = 14, memories: Bool, months: Bool,
                     calendar: Calendar, distance: (Double) -> String, duration: (Double) -> String) -> [Notice] {
        var result: [Notice] = []
        for offset in 0..<ahead where memories {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let due = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), due > now,
                  let memory = Self.memories(on: day, first: first, in: days, calendar: calendar).first else { continue }
            result.append(Notice(key: "memory:\(LocalStats.text(day, calendar: calendar))", title: memory.title,
                                 body: "\(distance(memory.sum.metres)) in \(duration(memory.sum.seconds)) unterwegs. Sieh dir den Tag noch einmal an.",
                                 due: due, link: "day=" + LocalStats.text(memory.day, calendar: calendar)))
        }
        // On the first of a month at 8 the report on the past month is still due, afterwards the next one.
        for offset in [0, 1] where months {
            guard let start = calendar.dateInterval(of: .month, for: now)?.start,
                  let next = calendar.date(byAdding: .month, value: offset, to: start),
                  let due = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: next), due > now,
                  let past = calendar.date(byAdding: .month, value: -1, to: next),
                  let report = month(containing: past, in: days, calendar: calendar) else { continue }
            let label = String(LocalStats.text(past, calendar: calendar).prefix(7))
            result.append(Notice(key: "month:\(label)", title: "Dein Monat: \(monthName(past, calendar: calendar))",
                                 body: "\(distance(report.sum.metres)) an \(report.activeDays) \(report.activeDays == 1 ? "Tag" : "Tagen").",
                                 due: due, link: "month=" + label))
        }
        return result
    }

    static func monthName(_ day: Date, calendar: Calendar) -> String {
        let names = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        return names[calendar.component(.month, from: day) - 1]
    }
}
