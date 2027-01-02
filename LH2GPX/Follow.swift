import Foundation

// Following a way, comparing the same way, and the year as a story (tested on Linux). Same values as in the Android app.

/// A line to walk along: a track of one's own or a planned tour from a file without times.
struct FollowRoute: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    /// lat, lon, lat, lon …
    let places: [Double]
    let metres: Double

    init?(id: UUID = UUID(), name: String, places list: [(lat: Double, lon: Double)]) {
        var flat: [Double] = [], metres = 0.0
        var last: (lat: Double, lon: Double)?
        for (index, place) in list.enumerated() {
            guard let old = last else { flat = [place.lat, place.lon]; last = place; continue }
            let step = TrackAnalytics.haversine(lat1: old.lat, lon1: old.lon, lat2: place.lat, lon2: place.lon)
            // Closer points only cost time; the end always stays.
            guard step >= 5 || index == list.count - 1 && step > 0 else { continue }
            flat += [place.lat, place.lon]
            metres += step
            last = place
        }
        guard flat.count >= 4, metres >= 50 else { return nil }
        self.id = id
        self.name = name
        places = flat
        self.metres = metres
    }
}

/// Where one is along a route. Works on every position, also in the background.
struct RouteGuide: Equatable, Sendable {
    enum Event: Equatable { case left(Double), back, arrived }

    let route: FollowRoute
    let reversed: Bool
    /// Metres from the start of the chosen direction.
    private(set) var progress = 0.0
    /// Newly reached metres. Going back and forth or a jump to another part does not count.
    private(set) var covered = 0.0
    /// Metres beside the route, nil while on it.
    private(set) var beside: Double?
    /// Was on the route at least once.
    private(set) var joined = false
    private(set) var arrived = false
    private var reach = 0.0
    private var strikes = 0
    private let places: [Double]
    private let marks: [Double]

    var metres: Double { marks.last ?? 0 }
    var remaining: Double { max(0, metres - progress) }

    init(_ route: FollowRoute, reversed: Bool = false) {
        self.route = route
        self.reversed = reversed
        places = reversed
            ? stride(from: route.places.count - 2, through: 0, by: -2).flatMap { [route.places[$0], route.places[$0 + 1]] }
            : route.places
        marks = Self.marks(places)
    }

    static func marks(_ places: [Double]) -> [Double] {
        stride(from: 2, to: places.count - 1, by: 2).reduce(into: [0]) { sum, at in
            sum.append(sum.last! + TrackAnalytics.haversine(lat1: places[at - 2], lon1: places[at - 1], lat2: places[at], lon2: places[at + 1]))
        }
    }

    /// The nearest place between two distances along a line. `pull` prefers places close to `around`.
    static func nearest(lat: Double, lon: Double, places: [Double], marks: [Double], from: Double, to: Double,
                        around: Double = 0, pull: Double = 0) -> (distance: Double, at: Double)? {
        let scale = max(0.01, cos(lat * .pi / 180))
        func flat(_ index: Int) -> (x: Double, y: Double) {
            ((places[index * 2 + 1] - lon) * scale * 111_195, (places[index * 2] - lat) * 111_195)
        }
        var best: (distance: Double, at: Double)?, score = Double.infinity
        for index in 0..<max(0, marks.count - 1) where marks[index + 1] >= from && marks[index] <= to {
            let length = marks[index + 1] - marks[index]
            guard length > 0 else { continue }
            let a = flat(index), b = flat(index + 1), dx = b.x - a.x, dy = b.y - a.y, square = dx * dx + dy * dy
            var t = square > 0 ? -(a.x * dx + a.y * dy) / square : 0
            t = min(min(1, (to - marks[index]) / length), max(max(0, (from - marks[index]) / length), t))
            let x = a.x + t * dx, y = a.y + t * dy, distance = (x * x + y * y).squareRoot(), at = marks[index] + t * length
            // Turning round on a way there and back: both halves are equally close, going on is more likely.
            let value = distance + pull * (at < around ? 3 * (around - at) : at - around)
            if value < score { score = value; best = (distance, at) }
        }
        return best
    }

    /// Continues after the app was closed.
    mutating func restore(progress: Double, covered: Double, joined: Bool, arrived: Bool) {
        self.progress = min(metres, max(0, progress))
        self.covered = covered
        self.joined = joined
        self.arrived = arrived
        reach = self.progress
    }

    mutating func add(lat: Double, lon: Double, accuracy: Double) -> Event? {
        guard accuracy >= 0, accuracy <= 100 else { return nil }
        let limit = max(50, 2 * accuracy)
        func find(_ from: Double, _ to: Double, _ pull: Double) -> (distance: Double, at: Double)? {
            Self.nearest(lat: lat, lon: lon, places: places, marks: marks, from: from, to: to, around: progress, pull: pull)
        }
        // First around the last place, so that a loop or a way there and back is not mixed up with its other half.
        let near = find(progress - 100, progress + 1000, 0.1)
        let jumps = near.map { $0.distance > limit } ?? true
        guard let hit = jumps ? find(0, metres, 0.001) : near else { return nil }

        guard hit.distance <= limit, beside == nil || hit.distance <= 30 else {
            strikes = hit.distance > limit ? strikes + 1 : 0
            if beside != nil { beside = hit.distance; return nil }
            guard strikes >= 2 else { return nil }
            beside = hit.distance
            return joined ? .left(hit.distance) : nil
        }
        strikes = 0
        let returned = beside != nil && joined
        beside = nil
        joined = true
        progress = hit.at
        if jumps { reach = hit.at } else if hit.at > reach { covered += hit.at - reach; reach = hit.at }
        if !arrived, remaining < 30, covered >= metres * 0.9 { arrived = true; return .arrived }
        return returned ? .back : nil
    }
}

// MARK: - The same way again

enum SameWay {
    static let shortest = 500.0

    /// A whole track as one line.
    struct Line: Sendable {
        let id: UUID
        let local: Bool
        let start: Date
        let metres: Double
        fileprivate let places: [Double]
        fileprivate let marks: [Double]

        init?(id: UUID, local: Bool, ways: [Way]) {
            let list = ways.sorted { $0.start < $1.start }
            guard let first = list.first, list.reduce(0, { $0 + $1.metres }) >= SameWay.shortest else { return nil }
            self.id = id
            self.local = local
            start = first.start
            places = list.flatMap { $0.places.map(Double.init) }
            marks = RouteGuide.marks(places)
            metres = marks.last ?? 0
        }

        fileprivate func place(_ at: Double) -> (lat: Double, lon: Double) {
            var low = 0, high = marks.count - 1
            while low < high - 1 { let middle = (low + high) / 2; if marks[middle] <= at { low = middle } else { high = middle } }
            let length = marks[high] - marks[low], t = length > 0 ? min(1, max(0, (at - marks[low]) / length)) : 0
            func mix(_ k: Int) -> Double { places[low * 2 + k] + (places[high * 2 + k] - places[low * 2 + k]) * t }
            return (mix(0), mix(1))
        }
    }

    /// Length within 10 %, and 18 of 20 places at most 60 m from the same part of the other way. Same direction only.
    static func matches(_ a: Line, _ b: Line) -> Bool {
        guard a.metres >= shortest, b.metres >= shortest, abs(a.metres - b.metres) <= a.metres * 0.1 else { return false }
        var misses = 0
        for index in 0..<20 {
            let share = Double(index) / 19, place = a.place(share * a.metres), at = share * b.metres, room = 0.05 * b.metres
            let found = RouteGuide.nearest(lat: place.lat, lon: place.lon, places: b.places, marks: b.marks, from: at - room, to: at + room)
            if (found?.distance ?? .infinity) > 60 { misses += 1 }
            if misses > 2 { return false }
        }
        return true
    }

    struct Trip: Equatable, Identifiable, Sendable {
        let id: UUID
        let local: Bool
        let start: Date
        let metres: Double
        /// In motion.
        let seconds: Double
    }
    struct Result: Equatable, Sendable {
        /// The newest first.
        let trips: [Trip]
        var best: Trip? { trips.min { $0.seconds < $1.seconds } }
        var mean: Double { trips.isEmpty ? 0 : trips.reduce(0) { $0 + $1.seconds } / Double(trips.count) }
    }

    /// nil if this way was walked only once.
    static func find(_ track: UUID, in book: MapBook, seconds: (Line) -> Double?) -> Result? {
        var groups: [UUID: [MapWay]] = [:]
        for item in book.ways where !item.history { groups[item.track, default: []].append(item) }
        func line(_ id: UUID) -> Line? { groups[id].flatMap { list in Line(id: id, local: list[0].local, ways: list.map(\.way)) } }
        guard let own = line(track), let box = groups[track].map(Self.box) else { return nil }
        let trips = groups.keys.compactMap { id -> Trip? in
            // Comparing rectangles first is quick even with thousands of tracks.
            guard id == track || Self.touch(box, Self.box(groups[id]!)), let other = line(id), id == track || matches(own, other),
                  let time = seconds(other), time > 0 else { return nil }
            return Trip(id: id, local: other.local, start: other.start, metres: other.metres, seconds: time)
        }
        guard trips.count > 1, trips.contains(where: { $0.id == track }) else { return nil }
        return Result(trips: trips.sorted { $0.start > $1.start })
    }

    private static func box(_ list: [MapWay]) -> (s: Float, n: Float, w: Float, e: Float) {
        list.reduce((Float.infinity, -Float.infinity, Float.infinity, -Float.infinity)) {
            (min($0.0, $1.south), max($0.1, $1.north), min($0.2, $1.west), max($0.3, $1.east))
        }
    }
    private static func touch(_ a: (s: Float, n: Float, w: Float, e: Float), _ b: (s: Float, n: Float, w: Float, e: Float)) -> Bool {
        a.s <= b.n && b.s <= a.n && a.w <= b.e && b.w <= a.e
    }
}

/// Ways of the phone for everyone who needs them; read again only when `key` changes.
actor WayShelf {
    static let shared = WayShelf()
    private var key = ""
    private var work: Task<MapBook, Never>?
    private var times: [UUID: (metres: Double, seconds: Double)] = [:]

    func book(from store: SyncStore, running: UUID?, key wanted: String) async -> MapBook {
        let name = "\(wanted) \(running?.uuidString ?? "")"
        if name != key || work == nil {
            key = name
            work?.cancel()
            work = Task.detached(priority: .userInitiated) { MapBook.read(from: store, running: running, calendar: .current) }
        }
        // Replaced in the meantime: the newer one counts, a cancelled one is incomplete.
        while let job = work {
            let found = await job.value
            if !job.isCancelled { return found }
        }
        return MapBook()
    }

    func same(as track: UUID, from store: SyncStore, running: UUID?, key: String) async -> SameWay.Result? {
        let book = await book(from: store, running: running, key: key)
        guard !Task.isCancelled else { return nil }
        let local = Dictionary(store.localRecordings().map { ($0.id, $0) }) { a, _ in a }
        return SameWay.find(track, in: book) { line in
            if let known = times[line.id], known.metres == line.metres { return known.seconds }
            let points = line.local ? local[line.id]?.points ?? [] : store.trackPoints(line.id)
            guard !points.isEmpty else { return nil }
            let seconds = TrackAnalytics.summarize(points).movingSeconds
            times[line.id] = (line.metres, seconds)
            return seconds
        }
    }
}

// MARK: - A year

struct YearStory: Equatable, Sendable {
    struct Step: Equatable, Identifiable, Sendable { let id: Int; let metres: Double }
    let year: Int
    var metres = 0.0, seconds = 0.0, climb = 0.0
    var activeDays = 0
    var longestDay: Date?
    var longestMetres = 0.0
    /// 1...12
    var bestMonth: Int?
    var bestMonthMetres = 0.0
    /// Sum up to each day of the year, today at the latest.
    var line: [Step] = []
    /// The whole year before; empty without ways.
    var before: [Step] = []
    /// The year before up to the same day.
    var beforeMetres = 0.0

    static func make(_ days: [Date: DayBook.Sum], year: Int, today: Date, calendar: Calendar) -> YearStory? {
        func sums(_ year: Int) -> (steps: [Step], range: DateInterval)? {
            guard let first = calendar.date(from: DateComponents(year: year)), let range = calendar.dateInterval(of: .year, for: first) else { return nil }
            var total = 0.0, steps: [Step] = []
            let end = min(range.end, calendar.startOfDay(for: today).addingTimeInterval(1))
            var day = range.start
            while day < end {
                total += days[day]?.metres ?? 0
                steps.append(Step(id: steps.count + 1, metres: total))
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = calendar.startOfDay(for: next)
            }
            return (steps, range)
        }
        guard let own = sums(year), let total = own.steps.last?.metres, total > 0 else { return nil }
        var story = YearStory(year: year)
        story.line = own.steps
        story.metres = total
        var months = [Double](repeating: 0, count: 12)
        for (day, sum) in days where sum.metres > 0 && day >= own.range.start && day < own.range.end {
            story.activeDays += 1
            story.seconds += sum.seconds
            story.climb += sum.climb
            months[calendar.component(.month, from: day) - 1] += sum.metres
            if sum.metres > story.longestMetres { story.longestMetres = sum.metres; story.longestDay = day }
        }
        if let best = months.indices.max(by: { months[$0] < months[$1] }) { story.bestMonth = best + 1; story.bestMonthMetres = months[best] }
        if let old = sums(year - 1)?.steps, (old.last?.metres ?? 0) > 0 {
            story.before = old
            story.beforeMetres = own.steps.count >= 365 ? old.last!.metres : old[min(old.count, own.steps.count) - 1].metres
        }
        return story
    }
}
